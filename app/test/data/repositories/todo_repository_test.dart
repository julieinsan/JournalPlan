import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/dates.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';

import '../../support/test_db.dart';

void main() {
  late AppDatabase db;
  late TodoRepository repo;
  late DateTime now;

  /// Opens the app on [day] (09:00).
  void openOn(DateTime day) => now = DateTime(day.year, day.month, day.day, 9);

  setUp(() {
    db = testDatabase();
    openOn(DateTime(2026, 12, 3));
    repo = TodoRepository(db, Hlc('mac-test', now: () => now), now: () => now);
  });
  tearDown(() => db.close());

  Future<List<Todo>> day(String d) => repo.watchDay(d).first;
  Future<List<String>> texts(String d) async => [
    for (final t in await day(d)) t.body,
  ];
  Future<Set<String>> outbox() async => {
    for (final r in await db.select(db.outbox).get()) r.filePath,
  };

  group('CRUD', () {
    test('add trims, stamps and queues the day file', () async {
      final t = (await repo.add('2026-12-03', '  Call mum  '))!;
      expect(t.body, 'Call mum');
      expect(t.done, isFalse);
      expect(t.deviceId, 'mac-test');
      expect(Hlc.parse(t.updatedAt), isNotNull);
      expect(await outbox(), {'2026/days/2026-12-03.json'});
    });

    test('blank text is ignored', () async {
      expect(await repo.add('2026-12-03', '   '), isNull);
      expect(await day('2026-12-03'), isEmpty);
    });

    test('check, uncheck, edit, due date', () async {
      final t = (await repo.add('2026-12-03', 'Write'))!;
      await repo.setDone(t.id, done: true);
      var row = (await repo.byId(t.id))!;
      expect(row.done, isTrue);
      expect(row.updatedAt.compareTo(t.updatedAt), greaterThan(0));

      await repo.setDone(t.id, done: false);
      await repo.editText(t.id, ' Write the intro ');
      await repo.setDueDate(t.id, '2026-12-05');
      row = (await repo.byId(t.id))!;
      expect(row.done, isFalse);
      expect(row.body, 'Write the intro');
      expect(row.dueDate, '2026-12-05');
      expect(row.date, '2026-12-03', reason: 'a due date does not move it');

      await repo.setDueDate(t.id, null);
      await repo.editText(t.id, '   ');
      row = (await repo.byId(t.id))!;
      expect(row.dueDate, isNull);
      expect(row.body, 'Write the intro', reason: 'blank edit ignored');
    });

    test('delete is a tombstone and restore brings it back', () async {
      final t = (await repo.add('2026-12-03', 'Bins'))!;
      await repo.delete(t.id);
      expect(await day('2026-12-03'), isEmpty);
      final tomb = (await repo.byId(t.id))!;
      expect(tomb.deletedAt, isNotNull);
      expect(tomb.updatedAt.compareTo(t.updatedAt), greaterThan(0));

      await repo.restore(t.id);
      expect(await texts('2026-12-03'), ['Bins']);
    });
  });

  group('ordering', () {
    test('new to-dos go to the end', () async {
      for (final s in ['a', 'b', 'c']) {
        await repo.add('2026-12-03', s);
      }
      expect(await texts('2026-12-03'), ['a', 'b', 'c']);
    });

    test('reorder and move', () async {
      final ids = <String>[];
      for (final s in ['a', 'b', 'c', 'd']) {
        ids.add((await repo.add('2026-12-03', s))!.id);
      }
      await repo.reorder('2026-12-03', [ids[2], ids[0], ids[1], ids[3]]);
      expect(await texts('2026-12-03'), ['c', 'a', 'b', 'd']);

      await repo.move('2026-12-03', 0, 3);
      expect(await texts('2026-12-03'), ['a', 'b', 'd', 'c']);
      await repo.move('2026-12-03', 2, 1);
      expect(await texts('2026-12-03'), ['a', 'd', 'b', 'c']);
      // Out of range: clamped or ignored.
      await repo.move('2026-12-03', 0, -1);
      await repo.move('2026-12-03', 9, 0);
      expect(await texts('2026-12-03'), ['a', 'd', 'b', 'c']);
    });

    test('reorder only rewrites rows that moved', () async {
      final a = (await repo.add('2026-12-03', 'a'))!;
      final b = (await repo.add('2026-12-03', 'b'))!;
      final c = (await repo.add('2026-12-03', 'c'))!;
      await repo.reorder('2026-12-03', [a.id, c.id, b.id]);
      expect((await repo.byId(a.id))!.updatedAt, a.updatedAt);
      expect((await repo.byId(b.id))!.updatedAt, isNot(b.updatedAt));
    });

    test('days are independent', () async {
      await repo.add('2026-12-03', 'today');
      await repo.add('2026-12-04', 'tomorrow');
      expect(await texts('2026-12-03'), ['today']);
      expect(await texts('2026-12-04'), ['tomorrow']);
    });
  });

  group('carry-over', () {
    test('unfinished to-dos move to today, on top, flagged', () async {
      openOn(DateTime(2026, 12, 2));
      await repo.add('2026-12-02', 'left open');
      final done = (await repo.add('2026-12-02', 'finished'))!;
      await repo.setDone(done.id, done: true);
      await repo.add('2026-12-03', 'planned for Thursday');

      openOn(DateTime(2026, 12, 3));
      expect(await repo.carryOver(), 1);

      final today = await day('2026-12-03');
      expect(
        [for (final t in today) t.body],
        ['left open', 'planned for Thursday'],
      );
      expect(today.first.carriedFrom, '2026-12-02');
      expect(today.last.carriedFrom, isNull);
      expect(await texts('2026-12-02'), ['finished']);
      expect(
        await outbox(),
        containsAll(['2026/days/2026-12-02.json', '2026/days/2026-12-03.json']),
      );
    });

    test('is idempotent', () async {
      await repo.add('2026-12-01', 'x');
      expect(await repo.carryOver(), 1);
      final stamp = (await day('2026-12-03')).single.updatedAt;
      expect(await repo.carryOver(), 0);
      expect((await day('2026-12-03')).single.updatedAt, stamp);
    });

    test('across a skipped day keeps the original date and order', () async {
      await repo.add('2026-11-30', 'Mon 1');
      await repo.add('2026-11-30', 'Mon 2');
      await repo.add('2026-12-01', 'Tue');
      // App not opened on Wed 2 Dec; opened again Thu 3 Dec.
      expect(await repo.carryOver(), 3);
      final today = await day('2026-12-03');
      expect([for (final t in today) t.body], ['Mon 1', 'Mon 2', 'Tue']);
      expect(
        [for (final t in today) t.carriedFrom],
        ['2026-11-30', '2026-11-30', '2026-12-01'],
      );
    });

    test('carried twice still shows the first day it was planned', () async {
      openOn(DateTime(2026, 12, 1));
      await repo.add('2026-12-01', 'stubborn');
      openOn(DateTime(2026, 12, 2));
      await repo.carryOver();
      openOn(DateTime(2026, 12, 3));
      await repo.carryOver();
      expect((await day('2026-12-03')).single.carriedFrom, '2026-12-01');
    });

    test('across a month boundary', () async {
      openOn(DateTime(2026, 10, 31));
      await repo.add('2026-10-31', 'Halloween prep');
      openOn(DateTime(2026, 11, 1));
      expect(await repo.carryOver(), 1);
      expect(await texts('2026-11-01'), ['Halloween prep']);
    });

    test('across the year boundary out of ISO week 53', () async {
      // Thu 31 Dec 2026 is in 2026-W53; Mon 4 Jan 2027 starts 2027-W01.
      expect(isoWeekId(DateTime(2026, 12, 31)), '2026-W53');
      expect(isoWeekId(DateTime(2027, 1, 4)), '2027-W01');
      openOn(DateTime(2026, 12, 31));
      await repo.add('2026-12-31', 'Year-end review');
      // Closed over the long weekend.
      openOn(DateTime(2027, 1, 4));
      expect(await repo.carryOver(), 1);
      final t = (await day('2027-01-04')).single;
      expect(t.carriedFrom, '2026-12-31');
      expect(
        await outbox(),
        containsAll(['2026/days/2026-12-31.json', '2027/days/2027-01-04.json']),
      );
    });

    test('future days and deleted to-dos are left alone', () async {
      await repo.add('2026-12-07', 'next week');
      final gone = (await repo.add('2026-12-01', 'deleted'))!;
      await repo.delete(gone.id);
      expect(await repo.carryOver(), 0);
      expect(await texts('2026-12-07'), ['next week']);
    });

    test('unchecking a done to-do on a past day moves it to today', () async {
      openOn(DateTime(2026, 12, 1));
      final t = (await repo.add('2026-12-01', 'oops, not done'))!;
      await repo.setDone(t.id, done: true);
      openOn(DateTime(2026, 12, 3));
      await repo.add('2026-12-03', 'already here');

      await repo.setDone(t.id, done: false);
      final today = await day('2026-12-03');
      expect(
        [for (final x in today) x.body],
        ['oops, not done', 'already here'],
      );
      expect(today.first.done, isFalse);
      expect(today.first.carriedFrom, '2026-12-01');
    });
  });

  test('open counts per day for a range', () async {
    await repo.add('2026-11-30', 'a');
    await repo.add('2026-11-30', 'b');
    final done = (await repo.add('2026-12-02', 'c'))!;
    await repo.setDone(done.id, done: true);
    await repo.add('2026-12-06', 'd');
    await repo.add('2026-12-07', 'outside');
    expect(await repo.watchOpenCounts('2026-11-30', '2026-12-06').first, {
      '2026-11-30': 2,
      '2026-12-06': 1,
    });
  });

  test('latestStamp seeds the clock past existing rows', () async {
    expect(await db.latestStamp(), isNull);
    final t = (await repo.add('2026-12-03', 'x'))!;
    expect(await db.latestStamp(), t.updatedAt);

    // A fresh clock that is behind (e.g. the wall clock went back).
    final behind = Hlc('mac-test', now: () => DateTime(2026, 1, 1))
      ..observe(await db.latestStamp());
    expect(behind.next().compareTo(t.updatedAt), greaterThan(0));
  });
}
