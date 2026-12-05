import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/dates.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/habit_week.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

/// A v7 id created at local [day] 08:00.
String idOn(DateTime day) => const Uuid().v7(
  config: V7Options(
    DateTime(day.year, day.month, day.day, 8).millisecondsSinceEpoch,
    null,
  ),
);

Habit habit(String name, {int days = everyDay, int target = 1, String? id}) =>
    Habit(
      id: id ?? idOn(DateTime(2026, 1, 1)),
      updatedAt: 'x',
      deviceId: 'd',
      name: name,
      daysOfWeek: days,
      targetCount: target,
      archived: false,
    );

HabitCheck check(Habit h, String date, [int count = 1]) => HabitCheck(
  id: '${h.id}/$date',
  updatedAt: 'x',
  deviceId: 'd',
  date: date,
  habitId: h.id,
  count: count,
);

const mon = 1, tue = 2, wed = 4, fri = 16, sat = 32, sun = 64;

void main() {
  group('scheduled days', () {
    test('each weekday maps to its bit, Monday first', () {
      // 30 Nov 2026 is a Monday.
      for (var i = 0; i < 7; i++) {
        final d = DateTime(2026, 11, 30 + i);
        expect(isScheduledOn(1 << i, d), isTrue, reason: '$d');
        expect(isScheduledOn(everyDay & ~(1 << i), d), isFalse, reason: '$d');
      }
    });

    test('presets and counts', () {
      expect(daysPerWeek(everyDay), 7);
      expect(daysPerWeek(weekdays), 5);
      expect(daysPerWeek(weekends), 2);
      expect(daysPerWeek(mon | wed | fri), 3);
      expect(daysPerWeek(0), 0);
    });

    test('descriptions', () {
      expect(describeDays(everyDay), 'Every day');
      expect(describeDays(weekdays), 'Weekdays');
      expect(describeDays(sat | sun), 'Weekends');
      expect(describeDays(mon | wed | fri), 'Mon, Wed, Fri');
      expect(describeDays(sun), 'Sun');
      expect(describeTarget(1), 'once a day');
      expect(describeTarget(2), 'twice a day');
      expect(describeTarget(8), '8 times a day');
    });

    test('start day comes from the v7 id; other ids have none', () {
      expect(habitStartDay(idOn(DateTime(2026, 12, 3))), DateTime(2026, 12, 3));
      expect(habitStartDay('not-a-uuid'), isNull);
      expect(habitStartDay(const Uuid().v4()), isNull);
    });
  });

  group('grid', () {
    test('Mon/Wed/Fri habit: only those days count', () {
      final h = habit('Run', days: mon | wed | fri);
      final w = buildHabitWeek(
        day: DateTime(2026, 12, 3),
        habits: [h],
        checks: [check(h, '2026-11-30'), check(h, '2026-12-01')], // Tue: extra
      );
      final states = [for (final c in w.rows.single.cells) c.state];
      expect(states, [
        HabitCellState.done,
        HabitCellState.extra,
        HabitCellState.open,
        HabitCellState.off,
        HabitCellState.open,
        HabitCellState.off,
        HabitCellState.off,
      ]);
      expect(w.scheduled, 3);
      expect(w.done, 1);
      expect(w.percent, 33);
      expect(w.complete, isFalse);
    });

    test('multi-count: partial until the target, then done', () {
      final h = habit('Water', target: 3, days: mon | tue | wed);
      final w = buildHabitWeek(
        day: DateTime(2026, 11, 30),
        habits: [h],
        checks: [
          check(h, '2026-11-30', 3),
          check(h, '2026-12-01', 2),
          check(h, '2026-12-02', 5), // more than the target still counts once
        ],
      );
      final cells = w.rows.single.cells;
      expect(cells[0].state, HabitCellState.done);
      expect(cells[1].state, HabitCellState.partial);
      expect(cells[1].fraction, closeTo(2 / 3, 1e-9));
      expect(cells[2].state, HabitCellState.done);
      expect(cells[2].fraction, 1);
      expect(w.done, 2);
      expect(w.scheduled, 3);
      expect(w.percent, 67);
    });

    test('completion % across habits; complete only when every cell is', () {
      final a = habit('A', days: weekdays);
      final b = habit('B', days: weekends, target: 2);
      final checks = [
        for (var d = 30; d <= 30 + 4; d++)
          check(a, dateKey(DateTime(2026, 11, d))),
        check(b, '2026-12-05', 2),
      ];
      var w = buildHabitWeek(
        day: DateTime(2026, 12, 1),
        habits: [a, b],
        checks: checks,
      );
      expect(w.scheduled, 7);
      expect(w.done, 6);
      expect(w.percent, 86);
      expect(w.complete, isFalse);

      w = buildHabitWeek(
        day: DateTime(2026, 12, 1),
        habits: [a, b],
        checks: [...checks, check(b, '2026-12-06', 2)],
      );
      expect(w.complete, isTrue);
      expect(w.percent, 100);
    });

    test('no habits or nothing scheduled: no %, never complete', () {
      final w = buildHabitWeek(
        day: DateTime(2026, 12, 3),
        habits: const [],
        checks: const [],
      );
      expect(w.percent, isNull);
      expect(w.complete, isFalse);
    });

    test('days before a habit existed are off; later habits are left out', () {
      final h = habit('New', id: idOn(DateTime(2026, 12, 3))); // Thursday
      final w = buildHabitWeek(
        day: DateTime(2026, 12, 1),
        habits: [h],
        checks: const [],
      );
      expect(
        [for (final c in w.rows.single.cells) c.scheduled],
        [false, false, false, true, true, true, true],
      );
      expect(w.scheduled, 4);

      final before = buildHabitWeek(
        day: DateTime(2026, 11, 25),
        habits: [h],
        checks: const [],
      );
      expect(before.rows, isEmpty);
    });

    test('checks of other habits and tombstoned checks are ignored', () {
      final h = habit('A');
      final other = habit('B', id: idOn(DateTime(2026, 2, 1)));
      final dead = HabitCheck(
        id: 'x',
        updatedAt: 'x',
        deviceId: 'd',
        date: '2026-12-02',
        habitId: h.id,
        count: 1,
        deletedAt: DateTime(2026, 12, 2),
      );
      final w = buildHabitWeek(
        day: DateTime(2026, 12, 2),
        habits: [h],
        checks: [check(other, '2026-12-01'), dead],
      );
      expect(w.done, 0);
    });
  });

  group('week boundaries', () {
    test('Sunday belongs to the week that started on Monday', () {
      final w = buildHabitWeek(
        day: DateTime(2026, 12, 6), // Sunday
        habits: [habit('A')],
        checks: const [],
      );
      expect(w.isoWeek, '2026-W49');
      expect(w.days.first, DateTime(2026, 11, 30));
      expect(w.days.last, DateTime(2026, 12, 6));
    });

    test('ISO week 53 spans the new year', () {
      final h = habit('A', days: sat | sun);
      final w = buildHabitWeek(
        day: DateTime(2027, 1, 2),
        habits: [h],
        checks: [check(h, '2027-01-02'), check(h, '2027-01-03')],
      );
      expect(w.isoWeek, '2026-W53');
      expect(w.days.first, DateTime(2026, 12, 28));
      expect(w.days.last, DateTime(2027, 1, 3));
      expect(w.complete, isTrue);
    });

    test('a check in the next week does not leak into this one', () {
      final h = habit('A', days: mon);
      final w = buildHabitWeek(
        day: DateTime(2026, 12, 3),
        habits: [h],
        checks: [check(h, '2026-12-07')],
      );
      expect(w.done, 0);
      expect(w.rows.single.cells.every((c) => c.count == 0), isTrue);
    });

    test('a week across the spring DST change still has 7 distinct days', () {
      // Europe/US DST changes fall on Sundays in March; dates are calendar
      // days, so the week is Mon 23 – Sun 29 Mar 2026 either way.
      final w = buildHabitWeek(
        day: DateTime(2026, 3, 29),
        habits: [habit('A')],
        checks: const [],
      );
      expect(w.days.map((d) => d.day), [23, 24, 25, 26, 27, 28, 29]);
    });
  });
}
