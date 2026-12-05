import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_db.dart';

import '../../support/fake_auth.dart';

/// Thursday 3 Dec 2026, 09:00.
final _fixedNow = DateTime(2026, 12, 3, 9);

Future<AppDatabase> _pump(
  WidgetTester tester, {
  required Size size,
  ThemeMode mode = ThemeMode.light,
  bool withTodos = false,
}) async {
  final db = widgetTestDatabase(tester);
  if (withTodos) await tester.runAsync(() => _seedTodos(db));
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
      ],
      child: JournalPlanApp(themeMode: mode),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// A realistic Thursday: one carried from Wednesday, one due, one
/// overdue, one done.
Future<void> _seedTodos(AppDatabase db) async {
  var now = DateTime(2026, 12, 2, 9);
  final repo = TodoRepository(db, Hlc('test-0001'), now: () => now);
  await repo.add('2026-12-02', 'Reply to Ana about the trip');
  await repo.add(
    '2026-12-03',
    'Draft the intro for chapter 3',
    dueDate: '2026-12-04',
  );
  final done = (await repo.add('2026-12-03', 'Pick up the dry cleaning'))!;
  await repo.add('2026-12-03', 'Call the vet', dueDate: '2026-12-01');
  await repo.setDone(done.id, done: true);
  now = _fixedNow;
}

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('opens on today with an empty daily page', (tester) async {
    await _pump(tester, size: const Size(1280, 900));
    expect(find.text('Thursday, December 3'), findsOneWidget);
    for (final b in ['priorities', 'todos', 'habits', 'prompt', 'journal']) {
      expect(find.byKey(Key('block-$b')), findsOneWidget);
    }
  });

  testWidgets('wide layout: two columns, priorities beside habits', (
    tester,
  ) async {
    await _pump(tester, size: const Size(1280, 900));
    final priorities = tester.getTopLeft(
      find.byKey(const Key('block-priorities')),
    );
    final habits = tester.getTopLeft(find.byKey(const Key('block-habits')));
    expect(priorities.dy, habits.dy);
    expect(priorities.dx, lessThan(habits.dx));
  });

  testWidgets('narrow layout: one column, prompt and habits first', (
    tester,
  ) async {
    await _pump(tester, size: const Size(412, 915));
    final prompt = tester.getTopLeft(find.byKey(const Key('block-prompt')));
    final habits = tester.getTopLeft(find.byKey(const Key('block-habits')));
    final todos = tester.getTopLeft(find.byKey(const Key('block-todos')));
    expect(prompt.dx, habits.dx);
    expect(prompt.dy, lessThan(habits.dy));
    expect(habits.dy, lessThan(todos.dy));
  });

  testWidgets('week strip selects another day and pages weeks', (tester) async {
    await _pump(tester, size: const Size(1280, 900));
    await tester.tap(find.bySemanticsLabel('Monday, November 30, 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Monday, November 30'), findsOneWidget);

    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    expect(find.text('Monday, December 7'), findsOneWidget);
  });

  testWidgets('narrow: week arrows sit beside the date, days get the width', (
    tester,
  ) async {
    await _pump(tester, size: const Size(412, 915));
    final heading = tester.getRect(find.text('Thu, December 3'));
    final next = tester.getRect(find.byTooltip('Next week'));
    final prev = tester.getRect(find.byTooltip('Previous week'));
    // Arrows on the heading's row, to its right.
    expect(next.center.dy, closeTo(heading.center.dy, 24));
    expect(prev.left, greaterThan(heading.left));
    // Each day cell is comfortably wider than the old ~41 px.
    final thu = tester.getRect(
      find.bySemanticsLabel('Today, Thursday, December 3, 2026'),
    );
    expect(thu.width, greaterThanOrEqualTo(50));

    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('Thu, Nov 26'), findsOneWidget);
  });

  testWidgets('narrow: the longest date heading fits on one line', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 800));
    // Move to Wednesday 30 Sep 2026: back 9 weeks, then tap Wednesday.
    for (var i = 0; i < 9; i++) {
      await tester.tap(find.byTooltip('Previous week'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.bySemanticsLabel('Wednesday, September 30, 2026'));
    await tester.pumpAndSettle();
    final heading = find.text('Wed, Sep 30');
    final style = tester.widget<Text>(heading).style!;
    expect(tester.getSize(heading).height, lessThan(style.fontSize! * 2));
  });

  testWidgets('wide: week arrows stay at the ends of the strip', (
    tester,
  ) async {
    await _pump(tester, size: const Size(1280, 900));
    final heading = tester.getRect(find.text('Thursday, December 3'));
    final prev = tester.getRect(find.byTooltip('Previous week'));
    expect(prev.bottom, lessThan(heading.top));
  });

  testWidgets('tap targets are at least 44 px', (tester) async {
    await _pump(tester, size: const Size(412, 915));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  group('goldens', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('today wide ${mode.name}', (tester) async {
        await _pump(tester, size: const Size(1280, 900), mode: mode);
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/today_wide_${mode.name}.png'),
        );
      });
      testWidgets('today narrow ${mode.name}', (tester) async {
        await _pump(tester, size: const Size(412, 915), mode: mode);
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/today_narrow_${mode.name}.png'),
        );
      });
      testWidgets('to-dos wide ${mode.name}', (tester) async {
        await _pump(
          tester,
          size: const Size(1280, 900),
          mode: mode,
          withTodos: true,
        );
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/todos_wide_${mode.name}.png'),
        );
      });
      testWidgets('to-dos narrow ${mode.name}', (tester) async {
        await _pump(
          tester,
          size: const Size(412, 1100),
          mode: mode,
          withTodos: true,
        );
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/todos_narrow_${mode.name}.png'),
        );
      });
    }
  });
}
