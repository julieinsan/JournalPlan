import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/week_plan.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

/// A habit whose v7 id says it was created at [created].
Habit habit(String name, DateTime created, {bool archived = false}) => Habit(
  id: const Uuid().v7(config: V7Options(created.millisecondsSinceEpoch, null)),
  updatedAt: 'x',
  deviceId: 'd',
  name: name,
  daysOfWeek: 0x7F,
  targetCount: 1,
  archived: archived,
);

void main() {
  group('priorities', () {
    test('encode trims, drops blanks, keeps at most three', () {
      final json = encodePriorities(const [
        Priority('  Ship M1.5 ', goal: ' Phase 1 '),
        Priority('   '),
        Priority('Call Mum'),
        Priority('Run twice'),
        Priority('A fourth'),
      ]);
      expect(jsonDecode(json), [
        {'text': 'Ship M1.5', 'goal': 'Phase 1'},
        {'text': 'Call Mum', 'goal': null},
        {'text': 'Run twice', 'goal': null},
      ]);
      expect(decodePriorities(json), const [
        Priority('Ship M1.5', goal: 'Phase 1'),
        Priority('Call Mum'),
        Priority('Run twice'),
      ]);
    });

    test('decode survives hand edits: bad JSON, bad entries', () {
      expect(decodePriorities(null), isEmpty);
      expect(decodePriorities(''), isEmpty);
      expect(decodePriorities('{oops'), isEmpty);
      expect(decodePriorities('{"text": "x"}'), isEmpty);
      expect(
        decodePriorities(
          '[{"text": "Keep"}, 3, {"goal": "no text"}, {"text": " "}, '
          '{"text": "Also", "goal": 7, "extra": true}]',
        ),
        const [Priority('Keep'), Priority('Also')],
      );
    });
  });

  group('weekHabitList', () {
    final mon = DateTime(2026, 11, 30, 9);
    final read = habit('Read', mon);
    final walk = habit('Walk', mon.add(const Duration(minutes: 1)));
    final water = habit('Water', mon.add(const Duration(minutes: 2)));
    final active = [read, walk, water];
    final setupAt = DateTime(2026, 12, 6, 18);

    test('no setup yet: every active habit, library order', () {
      expect(weekHabitList(active: active), active);
    });

    test('a setup: the chosen ones in chosen order, others left out', () {
      final sel = WeekSelection(
        isoWeek: '2026-W50',
        setupAt: setupAt,
        habitIds: [water.id, read.id],
      );
      expect(weekHabitList(active: active, selection: sel), [water, read]);
    });

    test('chosen habits since archived or deleted drop out', () {
      final sel = WeekSelection(
        isoWeek: '2026-W50',
        setupAt: setupAt,
        habitIds: [read.id, 'gone', walk.id],
      );
      expect(weekHabitList(active: [read, water], selection: sel), [read]);
    });

    test('a habit added after the setup joins the week', () {
      final stretch = habit('Stretch', DateTime(2026, 12, 8, 7));
      final sel = WeekSelection(
        isoWeek: '2026-W50',
        setupAt: setupAt,
        habitIds: [walk.id],
      );
      expect(weekHabitList(active: [...active, stretch], selection: sel), [
        walk,
        stretch,
      ]);
    });

    test('choosing none is a real choice: the week has no habits', () {
      final sel = WeekSelection(
        isoWeek: '2026-W50',
        setupAt: setupAt,
        habitIds: const [],
      );
      expect(weekHabitList(active: active, selection: sel), isEmpty);
    });
  });
}
