import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/app/theme.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/settings_repository.dart';
import 'package:journalplan/features/habits/habit_library.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_auth.dart';
import '../../support/test_db.dart';

Future<AppDatabase> _pump(WidgetTester tester) async {
  final db = widgetTestDatabase(tester);
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hlcProvider.overrideWithValue(Hlc('test-0001')),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 3, 9)),
        authServiceProvider.overrideWithValue(FakeAuthService()),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: HabitLibrarySection(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

Future<List<Habit>> _habits(WidgetTester tester, AppDatabase db) async =>
    (await tester.runAsync(() => db.select(db.habits).get()))!;

Future<void> _openMenu(WidgetTester tester, String name) async {
  await tester.tap(find.byTooltip('More for “$name”'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('add a Mon/Wed/Fri habit done twice a day', (tester) async {
    final db = await _pump(tester);
    await tester.tap(find.byKey(const Key('library-add')));
    await tester.pumpAndSettle();

    final save = find.byKey(const Key('habit-save'));
    // Blank name: Save is disabled.
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('habit-name')), 'Run');

    // Start from every day; keep Mon, Wed, Fri.
    for (final i in [1, 3, 5, 6]) {
      await tester.tap(find.byKey(Key('habit-day-$i')));
    }
    await tester.tap(find.byKey(const Key('habit-target-plus')));
    await tester.pumpAndSettle();
    expect(find.text('Mon, Wed, Fri'), findsOneWidget);
    expect(find.text('twice a day'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final h = (await _habits(tester, db)).single;
    expect(h.name, 'Run');
    expect(h.daysOfWeek, 1 | 4 | 16);
    expect(h.targetCount, 2);
    expect(find.text('Mon, Wed, Fri · twice a day'), findsOneWidget);
  });

  testWidgets('no days chosen: Save is disabled with a hint', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const Key('library-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('habit-name')), 'Run');
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byKey(Key('habit-day-$i')));
    }
    await tester.pumpAndSettle();
    expect(find.text('Pick at least one day.'), findsOneWidget);
    expect(
      tester.widget<TextButton>(find.byKey(const Key('habit-save'))).onPressed,
      isNull,
    );
  });

  testWidgets('edit, archive, restore and delete with undo', (tester) async {
    final db = await _pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HabitLibrarySection)),
    );
    await tester.runAsync(
      () => container.read(habitRepositoryProvider).add('Read'),
    );
    await tester.pumpAndSettle();

    // Edit by tapping the row.
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('habit-name')), 'Read 20 min');
    await tester.pump();
    await tester.tap(find.byKey(const Key('habit-save')));
    await tester.pumpAndSettle();
    expect(find.text('Read 20 min'), findsOneWidget);

    // Archive: moves under "Archived (1)".
    await _openMenu(tester, 'Read 20 min');
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(find.text('Archived (1)'), findsOneWidget);
    expect((await _habits(tester, db)).single.archived, isTrue);

    // Restore.
    await tester.tap(find.text('Archived (1)'));
    await tester.pumpAndSettle();
    await _openMenu(tester, 'Read 20 min');
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Archived (1)'), findsNothing);
    expect((await _habits(tester, db)).single.archived, isFalse);

    // Delete (only from the archive), then undo.
    await _openMenu(tester, 'Read 20 min');
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archived (1)'));
    await tester.pumpAndSettle();
    await _openMenu(tester, 'Read 20 min');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect((await _habits(tester, db)).single.deletedAt, isNotNull);
    expect(find.text('Read 20 min'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await _habits(tester, db)).single.deletedAt, isNull);
  });

  testWidgets('chime switch is on by default and persists off', (tester) async {
    final db = await _pump(tester);
    final tile = find.byKey(const Key('week-chime-switch'));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    final stored = await tester.runAsync(
      () =>
          SettingsRepository(db)
              .getBool(SettingsRepository.weekChimeKey, fallback: true),
    );
    expect(stored, isFalse);
  });
}
