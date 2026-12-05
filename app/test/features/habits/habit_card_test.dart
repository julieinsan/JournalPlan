import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/habit_week.dart';
import 'package:journalplan/data/repositories/habit_repository.dart';
import 'package:journalplan/data/repositories/settings_repository.dart';
import 'package:journalplan/features/habits/habit_card.dart';
import 'package:journalplan/features/habits/habit_count_check.dart';
import 'package:journalplan/features/habits/week_chime.dart';
import 'package:journalplan/widgets/ink_checkbox.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_auth.dart';
import '../../support/test_db.dart';

/// Thursday 3 Dec 2026, 09:00.
final _fixedNow = DateTime(2026, 12, 3, 9);

class FakeChime implements Chime {
  int plays = 0;
  @override
  Future<void> play() async => plays++;
}

const _mon = 1, _tue = 2, _wed = 4, _thu = 8, _fri = 16;

/// Habits created on Monday 30 Nov, so the whole week counts.
HabitRepository _seedRepo(AppDatabase db) =>
    HabitRepository(db, Hlc('test-0001'), now: () => DateTime(2026, 11, 30, 8));

Future<(AppDatabase, FakeChime)> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 900),
  ThemeMode mode = ThemeMode.light,
  Future<void> Function(AppDatabase db)? seed,
}) async {
  final db = widgetTestDatabase(tester);
  if (seed != null) await tester.runAsync(() => seed(db));
  final chime = FakeChime();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hlcProvider.overrideWithValue(Hlc('test-0001')),
        clockProvider.overrideWithValue(() => _fixedNow),
        authServiceProvider.overrideWithValue(FakeAuthService()),
        chimeProvider.overrideWithValue(chime),
      ],
      child: JournalPlanApp(themeMode: mode),
    ),
  );
  await tester.pumpAndSettle();
  return (db, chime);
}

/// A realistic week by Thursday morning.
Future<void> _seedWeek(AppDatabase db) async {
  var now = DateTime(2026, 11, 30, 8);
  final repo = HabitRepository(db, Hlc('test-0001'), now: () => now);
  final read = (await repo.add('Read 20 minutes'))!;
  now = now.add(const Duration(minutes: 1));
  final water = (await repo.add('Water', targetCount: 3))!;
  now = now.add(const Duration(minutes: 1));
  final run = (await repo.add('Run', daysOfWeek: _mon | _wed | _fri))!;
  now = now.add(const Duration(minutes: 1));
  await repo.add('Call a friend', daysOfWeek: weekends);
  now = DateTime(2026, 12, 3, 8);
  for (final d in ['2026-11-30', '2026-12-01', '2026-12-02']) {
    await repo.tap(read.id, d);
  }
  await repo.setCount(water.id, '2026-11-30', 3);
  await repo.setCount(water.id, '2026-12-01', 2);
  await repo.setCount(water.id, '2026-12-02', 3);
  await repo.setCount(water.id, '2026-12-03', 1);
  await repo.tap(run.id, '2026-11-30');
}

Finder _habitsCard() => find.byKey(const Key('block-habits'));

Finder _inCard(Finder f) => find.descendant(of: _habitsCard(), matching: f);

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('empty: add a habit from Today', (tester) async {
    await _pump(tester);
    expect(_inCard(find.textContaining('No habits yet')), findsOneWidget);

    await tester.tap(find.byKey(const Key('habit-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('habit-name')), 'Stretch');
    await tester.pump();
    await tester.tap(find.byKey(const Key('habit-save')));
    await tester.pumpAndSettle();

    expect(_inCard(find.text('Stretch')), findsNWidgets(2)); // row + grid
    expect(find.byKey(const Key('habit-grid')), findsOneWidget);
  });

  testWidgets('only habits scheduled for the day are listed', (tester) async {
    await _pump(
      tester,
      seed: (db) async {
        final repo = _seedRepo(db);
        await repo.add('Every day');
        await repo.add('Mondays', daysOfWeek: _mon);
      },
    );
    // Thursday: the Monday habit is only in the grid.
    expect(find.byType(InkCheckbox), findsOneWidget);
    expect(_inCard(find.text('Mondays')), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Monday, November 30, 2026'));
    await tester.pumpAndSettle();
    expect(find.byType(InkCheckbox), findsNWidgets(2));
  });

  testWidgets('one tap checks; the grid and % follow', (tester) async {
    final (db, _) = await _pump(
      tester,
      seed: (db) async {
        await _seedRepo(db).add('Read', daysOfWeek: _mon | _thu);
      },
    );
    expect(find.text('0 of 2 · 0%'), findsOneWidget);

    await tester.tap(find.byType(InkCheckbox));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 · 50%'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Read: 1 of 2 days done this week'),
      findsOneWidget,
    );

    final checks = await tester.runAsync(() => db.select(db.habitChecks).get());
    expect(checks!.single.date, '2026-12-03');
  });

  testWidgets('multi-count: tap counts up, long-press counts down', (
    tester,
  ) async {
    await _pump(
      tester,
      seed: (db) async {
        await _seedRepo(db).add('Water', targetCount: 3);
      },
    );
    final check = find.byType(HabitCountCheck);
    expect(_inCard(find.text('0 of 3')), findsOneWidget);
    await tester.tap(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(_inCard(find.text('2 of 3')), findsOneWidget);

    await tester.longPress(check);
    await tester.pumpAndSettle();
    expect(_inCard(find.text('1 of 3')), findsOneWidget);

    final semantics = tester.getSemantics(check);
    expect(semantics.label, 'Water');
    expect(semantics.value, '1 of 3');
  });

  testWidgets('days still to come cannot be checked', (tester) async {
    await _pump(
      tester,
      seed: (db) async {
        await _seedRepo(db).add('Read');
      },
    );
    await tester.tap(find.bySemanticsLabel('Friday, December 4, 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Checks open on the day.'), findsOneWidget);
    expect(find.byType(InkCheckbox), findsNothing);
  });

  testWidgets('yesterday can be caught up', (tester) async {
    final (db, _) = await _pump(
      tester,
      seed: (db) async {
        await _seedRepo(db).add('Read');
      },
    );
    await tester.tap(find.bySemanticsLabel('Wednesday, December 2, 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkCheckbox));
    await tester.pumpAndSettle();
    final checks = await tester.runAsync(() => db.select(db.habitChecks).get());
    expect(checks!.single.date, '2026-12-02');
  });

  group('week complete', () {
    Future<void> seed(AppDatabase db) async {
      // Only scheduled on Thursdays, so today's check completes the week.
      await _seedRepo(db).add('Thursday walk', daysOfWeek: _thu);
    }

    testWidgets('chimes once and says so', (tester) async {
      final (_, chime) = await _pump(tester, seed: seed);
      await tester.tap(find.byType(InkCheckbox));
      await tester.pumpAndSettle();
      expect(chime.plays, 1);
      expect(find.text(HabitCard.completeMessage), findsOneWidget);
      expect(_inCard(find.text('Week complete')), findsOneWidget);

      // Unchecking and checking again completes it again.
      await tester.tap(find.byType(InkCheckbox));
      await tester.pumpAndSettle();
      expect(chime.plays, 1);
      await tester.tap(find.byType(InkCheckbox));
      await tester.pumpAndSettle();
      expect(chime.plays, 2);
    });

    testWidgets('muted: no chime, still the quiet message', (tester) async {
      final (_, chime) = await _pump(
        tester,
        seed: (db) async {
          await seed(db);
          await SettingsRepository(db)
              .setBool(SettingsRepository.weekChimeKey, false);
        },
      );
      await tester.tap(find.byType(InkCheckbox));
      await tester.pumpAndSettle();
      expect(chime.plays, 0);
      expect(find.text(HabitCard.completeMessage), findsOneWidget);
    });

    testWidgets('a check that does not complete the week is silent', (
      tester,
    ) async {
      final (_, chime) = await _pump(
        tester,
        seed: (db) async {
          await _seedRepo(db).add('Read', daysOfWeek: _thu | _fri);
        },
      );
      await tester.tap(find.byType(InkCheckbox));
      await tester.pumpAndSettle();
      expect(chime.plays, 0);
      expect(find.text(HabitCard.completeMessage), findsNothing);
    });
  });

  testWidgets('a full week of checks on every day gives a correct grid', (
    tester,
  ) async {
    // Walk Monday to Sunday with the clock, checking each day's habits on
    // the day, as a week of real use would.
    final db = widgetTestDatabase(tester);
    var now = DateTime(2026, 11, 30, 8);
    final repo = HabitRepository(db, Hlc('test-0001'), now: () => now);
    final completed = await tester.runAsync(() async {
      final read = (await repo.add('Read'))!;
      final water = (await repo.add('Water', targetCount: 2))!;
      final run = (await repo.add('Run', daysOfWeek: _tue | _thu))!;
      var completedOn = <String>[];
      for (var i = 0; i < 7; i++) {
        now = DateTime(2026, 11, 30 + i, 20);
        final d =
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final week = await repo.loadWeek(d);
        for (final row in week.rows) {
          if (!row.cellOn(now).scheduled) continue;
          for (var n = 0; n < row.habit.targetCount; n++) {
            if (await repo.tap(row.habit.id, d)) completedOn.add(d);
          }
        }
      }
      final w = await repo.loadWeek('2026-12-06');
      expect(w.rowFor(read.id)!.done, 7);
      expect(w.rowFor(water.id)!.done, 7);
      expect(w.rowFor(run.id)!.done, 2);
      expect(w.scheduled, 16);
      expect(w.percent, 100);
      return completedOn;
    });
    // Only Sunday's last check completes the week.
    expect(completed, ['2026-12-06']);
  });

  testWidgets('Android: 48 px tap targets and contrast with habits listed', (
    tester,
  ) async {
    await _pump(tester, size: const Size(412, 1100), seed: _seedWeek);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    expect(tester.getSize(find.byType(InkCheckbox).first), const Size(48, 48));
  });

  testWidgets(
    'Mac and iPad: checks keep the 44 px Apple target',
    (tester) async {
      await _pump(tester, size: const Size(1280, 900), seed: _seedWeek);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      expect(
        tester.getSize(find.byType(InkCheckbox).first),
        const Size(44, 44),
      );
      expect(
        tester.getSize(find.byType(HabitCountCheck).first),
        const Size(44, 44),
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('narrow phone: the grid fits without overflow', (tester) async {
    await _pump(tester, size: const Size(360, 1100), seed: _seedWeek);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('habit-grid')), findsOneWidget);
  });

  group('goldens', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('habits wide ${mode.name}', (tester) async {
        await _pump(tester, mode: mode, seed: _seedWeek);
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/habits_wide_${mode.name}.png'),
        );
      });
      testWidgets('habits narrow ${mode.name}', (tester) async {
        await _pump(
          tester,
          size: const Size(412, 1100),
          mode: mode,
          seed: _seedWeek,
        );
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/habits_narrow_${mode.name}.png'),
        );
      });
    }
  });
}
