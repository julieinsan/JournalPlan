import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/week_plan.dart';
import 'package:journalplan/data/repositories/habit_repository.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:journalplan/data/repositories/week_repository.dart';

import '../../support/test_db.dart';

void main() {
  late AppDatabase db;
  late WeekRepository weeks;
  late HabitRepository habits;
  late DateTime now;

  setUp(() {
    db = testDatabase();
    // Habits are made on Monday 30 Nov 2026 (2026-W49).
    now = DateTime(2026, 11, 30, 9);
    final hlc = Hlc('mac-test', now: () => now);
    weeks = WeekRepository(db, hlc, now: () => now);
    habits = HabitRepository(db, hlc, now: () => now);
  });
  tearDown(() => db.close());

  Future<Set<String>> outbox() async => {
    for (final r in await db.select(db.outbox).get()) r.filePath,
  };

  Future<List<String>> weekNames(String date) async => [
    for (final r in (await habits.loadWeek(date)).rows) r.habit.name,
  ];

  Future<List<Habit>> threeHabits() async {
    final read = (await habits.add('Read'))!;
    now = now.add(const Duration(minutes: 1));
    final walk = (await habits.add('Walk'))!;
    now = now.add(const Duration(minutes: 1));
    final water = (await habits.add('Water'))!;
    return [read, walk, water];
  }

  test('first ever week: nothing set up, every active habit shows', () async {
    await threeHabits();
    expect(await weeks.week('2026-W49'), isNull);
    expect(await weeks.selection('2026-W49'), isNull);
    expect(await weeks.watchPriorities('2026-W49').first, isEmpty);
    expect(await weeks.watchSetUp('2026-W49').first, isFalse);
    expect(await weekNames('2026-12-03'), ['Read', 'Walk', 'Water']);
  });

  test(
    'saveSetup writes the week, its habits and queues the week file',
    () async {
      final [read, _, water] = await threeHabits();
      await db.delete(db.outbox).go();
      now = DateTime(2026, 12, 6, 18); // Sunday evening
      await weeks.saveSetup(
        '2026-W50',
        habitIds: [water.id, read.id],
        priorities: const [
          Priority(' Ship M1.5 ', goal: 'Phase 1'),
          Priority(''),
        ],
      );

      final w = (await weeks.week('2026-W50'))!;
      expect(w.id, WeekRepository.weekId('2026-W50'));
      expect(w.setupDoneAt, isNotNull);
      expect(w.deviceId, 'mac-test');
      expect(jsonDecode(w.top3), [
        {'text': 'Ship M1.5', 'goal': 'Phase 1'},
      ]);
      expect(await weeks.watchSetUp('2026-W50').first, isTrue);
      expect(await outbox(), {'2026/weeks/2026-W50.json'});

      final rows = await db.select(db.weekHabits).get();
      expect(rows.map((r) => r.id).toSet(), {
        WeekRepository.weekHabitId('2026-W50', water.id),
        WeekRepository.weekHabitId('2026-W50', read.id),
      });
      expect(await weekNames('2026-12-09'), ['Water', 'Read']);
      // The week before is untouched.
      expect(await weekNames('2026-12-03'), ['Read', 'Walk', 'Water']);
    },
  );

  test('later weeks keep the last setup until the next one', () async {
    final [read, walk, water] = await threeHabits();
    now = DateTime(2026, 12, 6, 18);
    await weeks.saveSetup('2026-W50', habitIds: [walk.id], priorities: []);
    expect(await weekNames('2026-12-16'), ['Walk']); // W51, missed Sunday
    expect(await weekNames('2027-01-01'), ['Walk']); // W53

    now = DateTime(2026, 12, 20, 18);
    await weeks.saveSetup(
      '2026-W52',
      habitIds: [read.id, water.id],
      priorities: [],
    );
    expect(await weekNames('2026-12-16'), ['Walk']);
    expect(await weekNames('2026-12-23'), ['Read', 'Water']);
    expect(await weekNames('2027-01-05'), ['Read', 'Water']); // 2027-W01
  });

  test('redoing a setup rewrites only what changed; removed habits are '
      'tombstoned and come back on the same row', () async {
    final [read, walk, water] = await threeHabits();
    now = DateTime(2026, 12, 6, 18);
    await weeks.saveSetup(
      '2026-W50',
      habitIds: [read.id, walk.id],
      priorities: [],
    );
    final readRow = (await db.select(db.weekHabits).get()).firstWhere(
      (r) => r.habitId == read.id,
    );

    now = DateTime(2026, 12, 7, 8);
    await weeks.saveSetup(
      '2026-W50',
      habitIds: [read.id, water.id],
      priorities: const [Priority('New plan')],
    );
    final rows = {
      for (final r in await db.select(db.weekHabits).get()) r.habitId: r,
    };
    expect(rows[read.id]!.updatedAt, readRow.updatedAt, reason: 'unchanged');
    expect(rows[walk.id]!.deletedAt, isNotNull);
    expect(rows[water.id]!.deletedAt, isNull);
    expect(await weekNames('2026-12-09'), ['Read', 'Water']);
    expect(await weeks.watchPriorities('2026-W50').first, const [
      Priority('New plan'),
    ]);

    await weeks.saveSetup('2026-W50', habitIds: [walk.id], priorities: []);
    final again = await db.select(db.weekHabits).get();
    expect(again, hasLength(3), reason: 'same ids, no new rows');
    expect(await weekNames('2026-12-09'), ['Walk']);
  });

  test(
    'a habit added after the setup joins that week and the ones after',
    () async {
      final [read, _, _] = await threeHabits();
      now = DateTime(2026, 12, 6, 18);
      await weeks.saveSetup('2026-W50', habitIds: [read.id], priorities: []);
      now = DateTime(2026, 12, 9, 7);
      await habits.add('Stretch');
      expect(await weekNames('2026-12-09'), ['Read', 'Stretch']);
      expect(await weekNames('2026-12-16'), ['Read', 'Stretch']);
    },
  );

  test('archived habits drop out of a chosen week', () async {
    final [read, walk, _] = await threeHabits();
    now = DateTime(2026, 12, 6, 18);
    await weeks.saveSetup(
      '2026-W50',
      habitIds: [read.id, walk.id],
      priorities: [],
    );
    await habits.archive(walk.id);
    expect(await weekNames('2026-12-09'), ['Read']);
  });

  test('the grid stream follows a setup as it is saved', () async {
    final [read, _, _] = await threeHabits();
    final stream = habits.watchWeek('2026-12-09');
    final names = stream
        .map((w) => [for (final r in w.rows) r.habit.name])
        .distinct((a, b) => a.join() == b.join());
    final seen = <List<String>>[];
    final sub = names.listen(seen.add);
    await pumpEventQueue();
    now = DateTime(2026, 12, 6, 18);
    await weeks.saveSetup('2026-W50', habitIds: [read.id], priorities: []);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen.first, ['Read', 'Walk', 'Water']);
    expect(seen.last, ['Read']);
  });

  test('a bad week id is refused', () {
    expect(
      () => weeks.saveSetup('2026-W99', habitIds: [], priorities: []),
      throwsFormatException,
    );
  });

  group('still open (the review list)', () {
    late TodoRepository todos;
    setUp(() {
      todos = TodoRepository(
        db,
        Hlc('mac-test', now: () => now),
        now: () => now,
      );
    });

    Future<List<String>> stillOpen(String today, String through) async => [
      for (final t
          in await todos
              .watchStillOpen(today: today, originThrough: through)
              .first)
        t.body,
    ];

    test(
      'lists unfinished to-dos the reviewed week left, oldest first',
      () async {
        now = DateTime(2026, 11, 25, 9); // W48
        await todos.add('2026-11-25', 'Old one');
        now = DateTime(2026, 12, 1, 9); // W49
        await todos.add('2026-12-01', 'Tuesday task');
        final done = (await todos.add('2026-12-02', 'Finished'))!;
        await todos.setDone(done.id, done: true);
        final gone = (await todos.add('2026-12-02', 'Deleted'))!;
        await todos.delete(gone.id);
        await todos.add('2026-12-10', 'Planned ahead');

        // Wednesday of W50, after carry-over moved them to today.
        now = DateTime(2026, 12, 9, 9);
        await todos.carryOver();
        await todos.add('2026-12-09', 'New today');
        expect(await stillOpen('2026-12-09', '2026-12-06'), [
          'Old one',
          'Tuesday task',
        ]);
      },
    );

    test('on Sunday the reviewed week is the one ending today', () async {
      now = DateTime(2026, 12, 6, 9);
      await todos.add('2026-12-06', 'Sunday chore');
      await todos.add('2026-12-07', 'Monday plan');
      expect(await stillOpen('2026-12-06', '2026-12-06'), ['Sunday chore']);
    });

    test('nothing open: empty', () async {
      expect(await stillOpen('2026-12-06', '2026-12-06'), isEmpty);
    });
  });

  test('a tombstoned week is treated as not set up', () async {
    now = DateTime(2026, 12, 6, 18);
    await weeks.saveSetup('2026-W50', habitIds: [], priorities: []);
    await (db.update(db.weeks)).write(WeeksCompanion(deletedAt: Value(now)));
    expect(await weeks.week('2026-W50'), isNull);
    expect(await weeks.selection('2026-W50'), isNull);
  });
}
