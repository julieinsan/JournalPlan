import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/models/week_plan.dart';
import 'package:journalplan/data/repositories/habit_repository.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:journalplan/data/repositories/week_repository.dart';
import 'package:journalplan/features/week_setup/week_setup_screen.dart';
import 'package:journalplan/widgets/ink_checkbox.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_auth.dart';
import '../../support/test_db.dart';

/// Sunday 6 Dec 2026, 18:00: planning 2026-W50, reviewing 2026-W49.
final _sunday = DateTime(2026, 12, 6, 18);

/// Wednesday 9 Dec 2026, 09:00.
final _wednesday = DateTime(2026, 12, 9, 9);

const _habitNames = ['Read', 'Walk', 'Water', 'Stretch', 'Journal', 'Piano'];

Future<void> _pump(
  WidgetTester tester,
  AppDatabase db, {
  DateTime? now,
  Size size = const Size(1280, 1000),
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // A fresh scope each time, as after closing and reopening the app.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hlcProvider.overrideWithValue(Hlc('test-0001')),
        clockProvider.overrideWithValue(() => now ?? _sunday),
        authServiceProvider.overrideWithValue(FakeAuthService()),
      ],
      child: JournalPlanApp(themeMode: mode),
    ),
  );
  await tester.pumpAndSettle();
}

/// Six habits from Monday 30 Nov, a week of checks (Read every day, Walk
/// three days, Water not at all) and two to-dos left open.
Future<void> _seed(AppDatabase db) async {
  var now = DateTime(2026, 11, 30, 8);
  final hlc = Hlc('test-0001', now: () => now);
  final habits = HabitRepository(db, hlc, now: () => now);
  final ids = <String>[];
  for (final n in _habitNames) {
    ids.add((await habits.add(n))!.id);
    now = now.add(const Duration(minutes: 1));
  }
  for (var d = 0; d < 7; d++) {
    now = DateTime(2026, 11, 30 + d, 20);
    final key =
        '2026-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    await habits.tap(ids[0], key);
    if (d.isEven && d < 6) await habits.tap(ids[1], key);
  }
  final todos = TodoRepository(db, hlc, now: () => now);
  now = DateTime(2026, 12, 2, 9);
  await todos.add('2026-12-02', 'Book the dentist');
  now = DateTime(2026, 12, 6, 9);
  await todos.add('2026-12-06', 'Return the library books');
}

Finder _step(String s) => find.text(s);

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('setup-next')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('Sunday: the banner opens setup; all four steps; Today shows '
      'the plan', (tester) async {
    final db = widgetTestDatabase(tester);
    await tester.runAsync(() => _seed(db));
    await _pump(tester, db);

    expect(find.byKey(const Key('week-setup-banner')), findsOneWidget);
    expect(find.text('Plan next week'), findsOneWidget);
    await tester.tap(find.byKey(const Key('week-setup-start')));
    await tester.pumpAndSettle();

    // 1. Look back at 30 Nov – 6 Dec.
    expect(find.text('Plan the week of Dec 7'), findsOneWidget);
    expect(_step('Step 1 of 4 · Look back'), findsOneWidget);
    expect(find.text('Nov 30 – Dec 6'), findsOneWidget);
    // Read 7 + Walk 3 of 42 scheduled days.
    expect(find.text('10 of 42 habit days done · 24%'), findsOneWidget);
    expect(find.byKey(const Key('habit-grid')), findsOneWidget);
    expect(find.text('Book the dentist'), findsOneWidget);
    expect(find.text('Return the library books'), findsOneWidget);
    expect(find.byKey(const Key('setup-back')), findsNothing);

    // Checking one off here marks it done.
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w is InkCheckbox && w.semanticLabel == 'Return the library books',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Return the library books'), findsNothing);

    // 2. Habits: all six start chosen, which warns but doesn't block.
    await _next(tester);
    expect(_step('Step 2 of 4 · Habits'), findsOneWidget);
    expect(find.textContaining('6 chosen. More than 5'), findsOneWidget);
    await tester.tap(find.text('Journal'));
    await tester.tap(find.text('Piano'));
    await tester.pumpAndSettle();
    expect(find.text('4 chosen.'), findsOneWidget);

    // 3. Top 3.
    await _next(tester);
    expect(_step('Step 3 of 4 · Top 3'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('priority-0')), 'Ship M1.5');
    await tester.enterText(
      find.byKey(const Key('priority-goal-0')),
      'Finish Phase 1',
    );
    await tester.enterText(find.byKey(const Key('priority-1')), 'Call Mum');
    await tester.pumpAndSettle();

    // Back and forward keep everything.
    await tester.tap(find.byKey(const Key('setup-back')));
    await tester.pumpAndSettle();
    expect(find.text('4 chosen.'), findsOneWidget);
    await _next(tester);
    expect(find.text('Ship M1.5'), findsOneWidget);
    expect(find.text('Finish Phase 1'), findsOneWidget);

    // 4. Themes, Monday to Sunday of the planned week.
    await _next(tester);
    expect(_step('Step 4 of 4 · Creative themes'), findsOneWidget);
    expect(find.text('Mon 7'), findsOneWidget);
    expect(find.text('Micro-fiction'), findsOneWidget);
    expect(find.text('Sun 13'), findsOneWidget);
    expect(find.byKey(const Key('setup-next')), findsNothing);

    await tester.tap(find.byKey(const Key('setup-finish')));
    await tester.pumpAndSettle();

    // Back on Sunday's page: the banner is gone, the snackbar offers Monday.
    expect(find.text('Sunday, December 6'), findsOneWidget);
    expect(find.byKey(const Key('week-setup-banner')), findsNothing);
    expect(
      find.text('Week of Dec 7 ${WeekSetupScreen.finishedMessage}'),
      findsOneWidget,
    );
    // This week still has all six habits and no priorities.
    expect(find.byKey(const Key('priority-row-0')), findsNothing);

    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('Monday, December 7'), findsOneWidget);
    expect(find.text('Top 3 next week'), findsOneWidget);
    expect(find.text('Ship M1.5'), findsOneWidget);
    expect(find.text('For: Finish Phase 1'), findsOneWidget);
    expect(find.text('Call Mum'), findsOneWidget);
    // The habit grid has the four chosen.
    final grid = find.byKey(const Key('habit-grid'));
    for (final n in ['Read', 'Walk', 'Water', 'Stretch']) {
      expect(
        find.descendant(of: grid, matching: find.textContaining(n)),
        findsWidgets,
        reason: n,
      );
    }
    for (final n in ['Journal', 'Piano']) {
      expect(
        find.descendant(of: grid, matching: find.textContaining(n)),
        findsNothing,
        reason: n,
      );
    }

    // Saved for sync, and the draft is gone.
    final w = await tester.runAsync(
      () => WeekRepository(db, Hlc('x')).week('2026-W50'),
    );
    expect(decodePriorities(w!.top3), hasLength(2));
    final draft = await tester.runAsync(() => db.select(db.settings).get());
    expect(draft!.where((s) => s.key == 'weekSetup.draft'), isEmpty);
  });

  testWidgets('resume halfway: close, reopen the app, carry on at step 3', (
    tester,
  ) async {
    final db = widgetTestDatabase(tester);
    await tester.runAsync(() => _seed(db));
    await _pump(tester, db);

    await tester.tap(find.byKey(const Key('week-setup-start')));
    await tester.pumpAndSettle();
    await _next(tester);
    await tester.tap(find.text('Piano'));
    await tester.pumpAndSettle();
    await _next(tester);
    await tester.enterText(find.byKey(const Key('priority-0')), 'Half a plan');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup-close')));
    await tester.pumpAndSettle();

    expect(find.text('Sunday, December 6'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.textContaining('step 3 of 4'), findsOneWidget);

    // The app is closed and opened again.
    await _pump(tester, db);
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(_step('Step 3 of 4 · Top 3'), findsOneWidget);
    expect(find.text('Half a plan'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup-back')));
    await tester.pumpAndSettle();
    expect(find.text('5 chosen.'), findsOneWidget);
  });

  testWidgets('first ever week: no habits, no to-dos, no history', (
    tester,
  ) async {
    final db = widgetTestDatabase(tester);
    await _pump(tester, db, now: _wednesday);

    // Not Sunday: no banner, but the priorities card offers the setup.
    expect(find.byKey(const Key('week-setup-banner')), findsNothing);
    await tester.tap(find.byKey(const Key('priorities-plan')));
    await tester.pumpAndSettle();
    expect(find.text('Plan the week of Dec 7'), findsOneWidget);
    expect(find.text('No habits were tracked that week.'), findsOneWidget);
    expect(find.text('Nothing left open. A clean start.'), findsOneWidget);

    await _next(tester);
    expect(find.textContaining('Your habit library is empty'), findsOneWidget);
    expect(find.text('None chosen.'), findsOneWidget);

    // Add one from here: it joins the library and this week.
    await tester.tap(find.byKey(const Key('setup-add-habit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('habit-name')), 'Walk');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('habit-save')));
    await tester.pumpAndSettle();
    expect(find.text('1 chosen.'), findsOneWidget);

    await _next(tester);
    await _next(tester);
    await tester.tap(find.byKey(const Key('setup-finish')));
    await tester.pumpAndSettle();

    expect(find.text('Wednesday, December 9'), findsOneWidget);
    expect(find.text('Top 3 this week'), findsOneWidget);
    expect(find.byKey(const Key('priorities-plan')), findsOneWidget);
    expect(find.text('Walk'), findsWidgets);
  });

  testWidgets('reopening a finished week starts from what was saved', (
    tester,
  ) async {
    final db = widgetTestDatabase(tester);
    await tester.runAsync(() async {
      await _seed(db);
      final habits = await db.select(db.habits).get();
      await WeekRepository(db, Hlc('x'), now: () => _wednesday).saveSetup(
        '2026-W50',
        habitIds: [habits.first.id],
        priorities: const [Priority('Already set')],
      );
    });
    await _pump(tester, db, now: _wednesday);
    expect(find.text('Already set'), findsOneWidget);
    await tester.tap(find.byKey(const Key('priorities-edit')));
    await tester.pumpAndSettle();
    await _next(tester);
    expect(find.text('1 chosen.'), findsOneWidget);
    await _next(tester);
    expect(find.text('Already set'), findsOneWidget);
  });

  testWidgets('footer opens the setup any day; past weeks cannot be planned', (
    tester,
  ) async {
    final db = widgetTestDatabase(tester);
    await _pump(tester, db, now: _wednesday);
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('Top 3 that week'), findsOneWidget);
    expect(find.text('No priorities were set that week.'), findsOneWidget);
    expect(find.byKey(const Key('priorities-plan')), findsNothing);

    await tester.tap(find.byKey(const Key('open-week-setup')));
    await tester.pumpAndSettle();
    expect(find.text('Plan the week of Dec 7'), findsOneWidget);
  });

  testWidgets(
    'every step meets tap-target and contrast guidelines',
    (tester) async {
      final db = widgetTestDatabase(tester);
      await tester.runAsync(() => _seed(db));
      await _pump(tester, db, size: const Size(412, 1400));
      await tester.tap(find.byKey(const Key('week-setup-start')));
      await tester.pumpAndSettle();
      final target = defaultTargetPlatform == TargetPlatform.android
          ? androidTapTargetGuideline
          : iOSTapTargetGuideline;
      for (var i = 0; i < 4; i++) {
        await expectLater(tester, meetsGuideline(target), reason: 'step $i');
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        if (i < 3) await _next(tester);
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  group('goldens', () {
    Future<void> openAt(
      WidgetTester tester,
      int step, {
      Size size = const Size(1280, 1000),
      ThemeMode mode = ThemeMode.light,
    }) async {
      final db = widgetTestDatabase(tester);
      await tester.runAsync(() => _seed(db));
      await _pump(tester, db, size: size, mode: mode);
      await tester.tap(find.byKey(const Key('week-setup-start')));
      await tester.pumpAndSettle();
      for (var i = 0; i < step; i++) {
        await _next(tester);
      }
      if (step == 2) {
        await tester.enterText(
          find.byKey(const Key('priority-0')),
          'Ship M1.5',
        );
        await tester.enterText(
          find.byKey(const Key('priority-goal-0')),
          'Finish Phase 1',
        );
        await tester.enterText(find.byKey(const Key('priority-1')), 'Call Mum');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
      }
    }

    const names = ['review', 'habits', 'priorities', 'themes'];
    for (var s = 0; s < 4; s++) {
      testWidgets('setup ${names[s]} wide light', (tester) async {
        await openAt(tester, s);
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/setup_${names[s]}_wide_light.png'),
        );
      });
    }
    testWidgets('setup habits narrow dark', (tester) async {
      await openAt(tester, 1, size: const Size(412, 915), mode: ThemeMode.dark);
      await expectLater(
        find.byType(JournalPlanApp),
        matchesGoldenFile('goldens/setup_habits_narrow_dark.png'),
      );
    });
    testWidgets('today sunday banner narrow light', (tester) async {
      final db = widgetTestDatabase(tester);
      await tester.runAsync(() => _seed(db));
      await _pump(tester, db, size: const Size(412, 915));
      await expectLater(
        find.byType(JournalPlanApp),
        matchesGoldenFile('goldens/today_sunday_banner_narrow_light.png'),
      );
    });
  });
}
