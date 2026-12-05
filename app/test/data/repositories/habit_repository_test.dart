import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/habit_week.dart';
import 'package:journalplan/data/repositories/habit_repository.dart';

import '../../support/test_db.dart';

void main() {
  late AppDatabase db;
  late HabitRepository repo;
  late DateTime now;

  /// Moves the clock to [day] 09:00.
  void openOn(DateTime day) => now = DateTime(day.year, day.month, day.day, 9);

  setUp(() {
    db = testDatabase();
    // Habits are created on Monday 30 Nov 2026 unless a test says otherwise.
    openOn(DateTime(2026, 11, 30));
    repo = HabitRepository(db, Hlc('mac-test', now: () => now), now: () => now);
  });
  tearDown(() => db.close());

  Future<Set<String>> outbox() async => {
    for (final r in await db.select(db.outbox).get()) r.filePath,
  };

  group('library', () {
    test(
      'add trims, stamps, defaults to every day once, queues settings',
      () async {
        final h = (await repo.add('  Read  '))!;
        expect(h.name, 'Read');
        expect(h.daysOfWeek, everyDay);
        expect(h.targetCount, 1);
        expect(h.archived, isFalse);
        expect(h.deviceId, 'mac-test');
        expect(Hlc.parse(h.updatedAt), isNotNull);
        expect(habitStartDay(h.id), DateTime(2026, 11, 30));
        expect(await outbox(), {'settings.json'});
      },
    );

    test('blank name or no days is refused; target is clamped', () async {
      expect(await repo.add('   '), isNull);
      expect(await repo.add('Run', daysOfWeek: 0), isNull);
      expect((await repo.add('Water', targetCount: 99))!.targetCount, 20);
      expect((await repo.add('Stretch', targetCount: 0))!.targetCount, 1);
      expect(await repo.watchLibrary().first, hasLength(2));
    });

    test('edit keeps fields it cannot accept', () async {
      final h = (await repo.add('Read'))!;
      await repo.edit(h.id, name: ' Read 20 min ', targetCount: 2);
      await repo.edit(h.id, name: '  ', daysOfWeek: 0);
      final row = (await repo.byId(h.id))!;
      expect(row.name, 'Read 20 min');
      expect(row.daysOfWeek, everyDay);
      expect(row.targetCount, 2);
      expect(row.updatedAt.compareTo(h.updatedAt), greaterThan(0));
    });

    test('archive hides from the week; delete tombstones; both undo', () async {
      final a = (await repo.add('A'))!;
      now = now.add(const Duration(minutes: 1));
      final b = (await repo.add('B'))!;
      await repo.archive(a.id);
      await repo.delete(b.id);
      expect((await repo.loadWeek('2026-12-01')).rows, isEmpty);
      final lib = await repo.watchLibrary().first;
      expect([for (final h in lib) h.name], ['A']);
      expect(lib.single.archived, isTrue);

      await repo.unarchive(a.id);
      await repo.restore(b.id);
      final week = await repo.loadWeek('2026-12-01');
      expect([for (final r in week.rows) r.habit.name], ['A', 'B']);
    });

    test('library lists active habits first, each in creation order', () async {
      final a = (await repo.add('A'))!;
      now = now.add(const Duration(minutes: 1));
      await repo.add('B');
      now = now.add(const Duration(minutes: 1));
      await repo.add('C');
      await repo.archive(a.id);
      final lib = await repo.watchLibrary().first;
      expect([for (final h in lib) h.name], ['B', 'C', 'A']);
    });
  });

  group('checks', () {
    test('once-a-day habit toggles and queues the day file', () async {
      final h = (await repo.add('Read'))!;
      await db.delete(db.outbox).go();
      await repo.tap(h.id, '2026-11-30');
      expect(await repo.countOn(h.id, '2026-11-30'), 1);
      expect(await outbox(), {'2026/days/2026-11-30.json'});
      await repo.tap(h.id, '2026-11-30');
      expect(await repo.countOn(h.id, '2026-11-30'), 0);
      // Still one row: unchecking sets the count to 0.
      expect(await db.select(db.habitChecks).get(), hasLength(1));
    });

    test('multi-count: tap counts up, wraps to 0 after the target', () async {
      final h = (await repo.add('Water', targetCount: 3))!;
      const d = '2026-11-30';
      final counts = <int>[];
      for (var i = 0; i < 4; i++) {
        await repo.tap(h.id, d);
        counts.add(await repo.countOn(h.id, d));
      }
      expect(counts, [1, 2, 3, 0]);
    });

    test('multi-count: undoOne steps down and stops at 0', () async {
      final h = (await repo.add('Water', targetCount: 3))!;
      const d = '2026-11-30';
      await repo.setCount(h.id, d, 2);
      await repo.undoOne(h.id, d);
      expect(await repo.countOn(h.id, d), 1);
      await repo.undoOne(h.id, d);
      await repo.undoOne(h.id, d);
      expect(await repo.countOn(h.id, d), 0);
    });

    test('setCount clamps to 0–target', () async {
      final h = (await repo.add('Water', targetCount: 3))!;
      await repo.setCount(h.id, '2026-11-30', 9);
      expect(await repo.countOn(h.id, '2026-11-30'), 3);
      await repo.setCount(h.id, '2026-11-30', -2);
      expect(await repo.countOn(h.id, '2026-11-30'), 0);
    });

    test('earlier days can be checked; later days cannot', () async {
      final h = (await repo.add('Read'))!;
      openOn(DateTime(2026, 12, 2));
      await repo.tap(h.id, '2026-12-01');
      await repo.tap(h.id, '2026-12-03');
      expect(await repo.countOn(h.id, '2026-12-01'), 1);
      expect(await repo.countOn(h.id, '2026-12-03'), 0);
    });

    test('check id is the same on every device for a habit and day', () async {
      final h = (await repo.add('Read'))!;
      final phone = HabitRepository(
        db,
        Hlc('android-test', now: () => now),
        now: () => now,
      );
      await repo.tap(h.id, '2026-11-30');
      await phone.setCount(h.id, '2026-11-30', 0);
      final rows = await db.select(db.habitChecks).get();
      expect(rows, hasLength(1));
      expect(rows.single.id, HabitRepository.checkId(h.id, '2026-11-30'));
      expect(rows.single.deviceId, 'android-test');
      expect(rows.single.count, 0);
    });
  });

  group('week', () {
    test('watchWeek updates as checks and habits change', () async {
      final h = (await repo.add('Read', daysOfWeek: 1))!; // Mondays
      final seen = <int?>[];
      final sub = repo.watchWeek('2026-12-02').listen((w) => seen.add(w.done));
      await pumpEventQueue();
      await repo.tap(h.id, '2026-11-30');
      await pumpEventQueue();
      await repo.archive(h.id);
      await pumpEventQueue();
      await sub.cancel();
      expect(seen.first, 0);
      expect(seen, contains(1));
      // Archived: no rows, so nothing done.
      expect(seen.last, 0);
    });

    test(
      'tap reports true only on the check that completes the week',
      () async {
        final a = (await repo.add('A', daysOfWeek: 1 | 2))!; // Mon, Tue
        final b = (await repo.add('B', daysOfWeek: 2, targetCount: 2))!; // Tue
        openOn(DateTime(2026, 12, 6)); // Sunday: the whole week is checkable
        expect(await repo.tap(a.id, '2026-11-30'), isFalse);
        expect(await repo.tap(a.id, '2026-12-01'), isFalse);
        expect(await repo.tap(b.id, '2026-12-01'), isFalse);
        expect(await repo.tap(b.id, '2026-12-01'), isTrue);
        expect((await repo.loadWeek('2026-12-01')).complete, isTrue);

        // Unchecking and re-checking completes it again.
        expect(await repo.undoOne(b.id, '2026-12-01'), isFalse);
        expect(await repo.tap(b.id, '2026-12-01'), isTrue);
        // A check on a day off does nothing to completion.
        expect(await repo.tap(a.id, '2026-12-03'), isFalse);
      },
    );

    test('a habit added mid-week only counts from that day', () async {
      openOn(DateTime(2026, 12, 3)); // Thursday
      final h = (await repo.add('New'))!;
      final w = await repo.loadWeek('2026-12-03');
      expect(w.rowFor(h.id)!.scheduled, 4);
    });

    test(
      'week 53: checks on 2 Jan 2027 land in 2026-W53 and 2027 files',
      () async {
        openOn(DateTime(2026, 12, 28));
        final h = (await repo.add('Read', daysOfWeek: 32))!; // Saturdays
        openOn(DateTime(2027, 1, 2));
        await db.delete(db.outbox).go();
        expect(await repo.tap(h.id, '2027-01-02'), isTrue);
        final w = await repo.loadWeek('2026-12-28');
        expect(w.isoWeek, '2026-W53');
        expect(w.complete, isTrue);
        expect(await outbox(), {'2027/days/2027-01-02.json'});
        // The following week starts fresh.
        expect((await repo.loadWeek('2027-01-04')).done, 0);
      },
    );
  });
}
