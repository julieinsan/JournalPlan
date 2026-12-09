import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/data/models/week_plan.dart';
import 'package:journalplan/features/week_setup/creative_themes.dart';
import 'package:journalplan/features/week_setup/week_setup_flow.dart';

void main() {
  group('setupTargetWeek', () {
    test('Sunday plans the coming week', () {
      expect(setupTargetWeek(DateTime(2026, 12, 6)), '2026-W50');
    });
    test('Monday to Saturday plan the current week', () {
      expect(setupTargetWeek(DateTime(2026, 12, 7)), '2026-W50');
      expect(setupTargetWeek(DateTime(2026, 12, 12)), '2026-W50');
    });
    test('across the year: Sunday 3 Jan 2027 plans 2027-W01', () {
      expect(setupTargetWeek(DateTime(2027, 1, 3)), '2027-W01');
      expect(setupTargetWeek(DateTime(2026, 12, 27)), '2026-W53');
    });
  });

  group('steps', () {
    final start = WeekSetupDraft(isoWeek: '2026-W50');

    test('starts at the review, four steps in order', () {
      expect(start.step, SetupStep.review);
      expect(start.isFirstStep, isTrue);
      expect(start.stepNumber, 1);
      expect(start.reviewWeek, '2026-W49');
      var d = start;
      final seen = [d.step];
      while (!d.isLastStep) {
        d = d.next();
        seen.add(d.step);
      }
      expect(seen, SetupStep.values);
      expect(d.stepNumber, 4);
    });

    test('next on the last step and back on the first stay put', () {
      expect(start.back(), start);
      final last = start.goTo(SetupStep.themes);
      expect(last.next(), last);
    });

    test('back and forward keep every choice', () {
      final d = start
          .next()
          .toggleHabit('a')
          .toggleHabit('b')
          .next()
          .setPriority(0, text: 'Ship it')
          .setPriority(0, goal: 'Phase 1');
      final round = d.back().back().next().next();
      expect(round, d);
      expect(round.step, SetupStep.priorities);
      expect(round.habitIds, ['a', 'b']);
      expect(
        round.priorities.first,
        const Priority('Ship it', goal: 'Phase 1'),
      );
    });

    test(
      'the review of the first week of a year is the last of the one before',
      () {
        expect(WeekSetupDraft(isoWeek: '2027-W01').reviewWeek, '2026-W53');
      },
    );
  });

  group('habits', () {
    test('toggle adds at the end and takes out', () {
      final d = WeekSetupDraft(isoWeek: '2026-W50', habitIds: ['a', 'b']);
      expect(d.toggleHabit('c').habitIds, ['a', 'b', 'c']);
      expect(d.toggleHabit('a').habitIds, ['b']);
      expect(d.toggleHabit('a').toggleHabit('a').habitIds, ['b', 'a']);
    });

    test('duplicates collapse', () {
      expect(
        WeekSetupDraft(isoWeek: '2026-W50', habitIds: ['a', 'a', 'b']).habitIds,
        ['a', 'b'],
      );
    });

    test('more than five is a warning, not a block', () {
      var d = WeekSetupDraft(isoWeek: '2026-W50');
      for (final id in ['1', '2', '3', '4', '5']) {
        d = d.toggleHabit(id);
      }
      expect(d.overHabitLimit, isFalse);
      d = d.toggleHabit('6');
      expect(d.overHabitLimit, isTrue);
      expect(d.goTo(SetupStep.habits).next().step, SetupStep.priorities);
    });

    test('chosenIn keeps library order and drops habits that are gone', () {
      final d = WeekSetupDraft(isoWeek: '2026-W50', habitIds: ['c', 'x', 'a']);
      expect(d.chosenIn(['a', 'b', 'c']), ['a', 'c']);
    });
  });

  group('priorities', () {
    test('always three slots', () {
      final d = WeekSetupDraft(
        isoWeek: '2026-W50',
        priorities: const [Priority('One')],
      );
      expect(d.priorities, const [Priority('One'), Priority(''), Priority('')]);
      expect(() => d.setPriority(3, text: 'x'), throwsRangeError);
    });
  });

  group('resume', () {
    test('JSON round trip, halfway through', () {
      final d = WeekSetupDraft(isoWeek: '2026-W50')
          .next()
          .toggleHabit('h1')
          .next()
          .setPriority(1, text: 'Draft the talk', goal: 'Speak more');
      final back = WeekSetupDraft.fromJson(jsonDecode(jsonEncode(d.toJson())));
      expect(back, d);
      expect(back!.step, SetupStep.priorities);
    });

    test('damaged or foreign drafts are ignored', () {
      expect(WeekSetupDraft.fromJson(null), isNull);
      expect(WeekSetupDraft.fromJson('nope'), isNull);
      expect(
        WeekSetupDraft.fromJson({'version': 2, 'isoWeek': '2026-W50'}),
        isNull,
      );
      expect(
        WeekSetupDraft.fromJson({'version': 1, 'isoWeek': '2026-W99'}),
        isNull,
      );
    });

    test(
      'unknown step or junk fields resume at the start, keeping the rest',
      () {
        final d = WeekSetupDraft.fromJson({
          'version': 1,
          'isoWeek': '2026-W50',
          'step': 'celebrate',
          'habitIds': ['a', 3, 'b'],
          'priorities': [
            {'text': 'One', 'goal': 'G'},
            'junk',
          ],
        })!;
        expect(d.step, SetupStep.review);
        expect(d.habitIds, ['a', 'b']);
        expect(d.priorities, const [
          Priority('One', goal: 'G'),
          Priority(''),
          Priority(''),
        ]);
      },
    );
  });

  test('a creative theme for every weekday', () {
    expect(weekdayThemes, hasLength(7));
    expect(themeFor(DateTime.monday).name, 'Micro-fiction');
    expect(themeFor(DateTime.sunday).name, 'Letter to future self');
  });
}
