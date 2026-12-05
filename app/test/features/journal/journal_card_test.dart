import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/day_repository.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';
import 'package:journalplan/features/journal/guiding_questions.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_auth.dart';
import '../../support/test_db.dart';

/// Thursday 3 Dec 2026, 21:00.
final _now = DateTime(2026, 12, 3, 21);
const _today = '2026-12-03';

Widget _app(AppDatabase db, {ThemeMode mode = ThemeMode.light}) =>
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hlcProvider.overrideWithValue(Hlc('test-0001', now: () => _now)),
        clockProvider.overrideWithValue(() => _now),
        authServiceProvider.overrideWithValue(FakeAuthService()),
      ],
      child: JournalPlanApp(themeMode: mode),
    );

Future<AppDatabase> _pump(
  WidgetTester tester, {
  AppDatabase? db,
  Size size = const Size(1280, 1400),
  ThemeMode mode = ThemeMode.light,
  Future<void> Function(AppDatabase db)? seed,
}) async {
  db ??= widgetTestDatabase(tester);
  if (seed != null) await tester.runAsync(() => seed(db!));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(db, mode: mode));
  await tester.pumpAndSettle();
  return db;
}

final _body = find.byKey(const Key('journal-body'));
final _gratitude = find.byKey(const Key('journal-gratitude'));

Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.enterText(field, text);
  await tester.pump();
}

Future<String> _stored(
  WidgetTester tester,
  AppDatabase db,
  String date,
) async => (await tester.runAsync(
  () => JournalRepository(db, Hlc('read')).body(date),
))!;

Future<Day?> _day(WidgetTester tester, AppDatabase db, String date) =>
    tester.runAsync<Day?>(() => DayRepository(db, Hlc('read')).day(date));

String _fieldText(WidgetTester tester, Finder f) =>
    tester.widget<TextField>(f).controller!.text;

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('shows the day’s guiding question over an empty page', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text(guidingQuestionFor(_now)), findsOneWidget);
    expect(find.text('Write freely…'), findsOneWidget);
    expect(_fieldText(tester, _body), '');
  });

  testWidgets('autosaves after typing pauses and says so', (tester) async {
    final db = await _pump(tester);
    await _type(tester, _body, 'Rode to the lake.');
    await tester.pump(const Duration(milliseconds: 500));
    expect(await _stored(tester, db, _today), '');
    expect(find.text('Saved'), findsNothing);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(await _stored(tester, db, _today), 'Rode to the lake.');
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('an entry survives closing and reopening the app', (
    tester,
  ) async {
    final db = await _pump(tester);
    const entry = '# Thursday\n\nFixed the bike. Rode to the lake.\n';
    await _type(tester, _body, entry);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    // "Kill": tear the whole app down, then start it again on the same DB.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pump(tester, db: db);
    expect(_fieldText(tester, _body), entry);
  });

  testWidgets('text typed just before leaving the day is still saved', (
    tester,
  ) async {
    final db = await _pump(tester);
    await _type(tester, _body, 'Quick thought');
    // No pause: straight to Monday.
    await tester.ensureVisible(
      find.bySemanticsLabel('Monday, November 30, 2026'),
    );
    await tester.tap(find.bySemanticsLabel('Monday, November 30, 2026'));
    await tester.pumpAndSettle();
    expect(await _stored(tester, db, _today), 'Quick thought');
    expect(_fieldText(tester, _body), '');

    // Write on Monday too, then come back: each day keeps its own entry.
    await _type(tester, _body, 'Catching up on Monday');
    await tester.ensureVisible(find.text('Today'));
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester, _body), 'Quick thought');
    expect(await _stored(tester, db, '2026-11-30'), 'Catching up on Monday');
  });

  testWidgets('going to the background saves at once', (tester) async {
    final db = await _pump(tester);
    await _type(tester, _body, 'Before the phone locks');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(await _stored(tester, db, _today), 'Before the phone locks');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('clearing the text clears the entry', (tester) async {
    final db = await _pump(tester);
    await _type(tester, _body, 'Draft');
    await tester.pump(const Duration(seconds: 1));
    await _type(tester, _body, '');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(await _stored(tester, db, _today), '');
    final row = await tester.runAsync(
      () => db.select(db.journalEntries).getSingle(),
    );
    expect(row!.deletedAt, isNotNull);
  });

  testWidgets('mood: tap to choose, tap again to clear', (tester) async {
    final db = await _pump(tester);
    final four = find.byKey(const Key('mood-4'));
    await tester.ensureVisible(four);
    await tester.tap(four);
    await tester.pumpAndSettle();
    expect((await _day(tester, db, _today))!.mood, 4);
    expect(tester.widget<IconButton>(four).isSelected, isTrue);
    expect(find.byTooltip('Mood 4 of 5: good'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mood-2')));
    await tester.pumpAndSettle();
    expect((await _day(tester, db, _today))!.mood, 2);
    expect(tester.widget<IconButton>(four).isSelected, isFalse);

    await tester.tap(find.byKey(const Key('mood-2')));
    await tester.pumpAndSettle();
    expect((await _day(tester, db, _today))!.mood, isNull);
  });

  testWidgets('gratitude saves on Enter and comes back on reopen', (
    tester,
  ) async {
    final db = await _pump(tester);
    await _type(tester, _gratitude, 'Ana’s soup');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await _day(tester, db, _today))!.gratitude, 'Ana’s soup');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pump(tester, db: db);
    expect(_fieldText(tester, _gratitude), 'Ana’s soup');
  });

  testWidgets('a pasted line break in gratitude becomes a space', (
    tester,
  ) async {
    await _pump(tester);
    await _type(tester, _gratitude, 'Sun\nand rain');
    expect(_fieldText(tester, _gratitude), 'Sun and rain');
  });

  testWidgets('days still to come can’t be written yet', (tester) async {
    await _pump(tester);
    await tester.tap(find.bySemanticsLabel('Friday, December 4, 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Come back on Friday to write.'), findsOneWidget);
    expect(_body, findsNothing);
    expect(find.byKey(const Key('mood-1')), findsNothing);
  });

  testWidgets('phone layout: mood and gratitude fit without overflow', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 800));
    await tester.ensureVisible(find.byKey(const Key('mood-5')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final five = tester.getRect(find.byKey(const Key('mood-5')));
    expect(five.right, lessThanOrEqualTo(360 - 16));
  });

  group('goldens', () {
    Future<void> seed(AppDatabase db) async {
      final hlc = Hlc('test-0001', now: () => _now);
      await JournalRepository(db, hlc).save(
        _today,
        'Fixed the bike at last and rode out to the lake. The light on the '
        'water at four o’clock was worth the cold hands.\n\n'
        'Tomorrow: lights for the bike, and call Ana back.',
      );
      await DayRepository(db, hlc).setMood(_today, 4);
      await DayRepository(db, hlc).setGratitude(_today, 'Ana’s soup');
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('journal ${mode.name}', (tester) async {
        await _pump(tester, mode: mode, seed: seed);
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/journal_${mode.name}.png'),
        );
      });
      testWidgets('journal narrow ${mode.name}', (tester) async {
        await _pump(
          tester,
          size: const Size(360, 1800),
          mode: mode,
          seed: seed,
        );
        await expectLater(
          find.byType(JournalPlanApp),
          matchesGoldenFile('goldens/journal_narrow_${mode.name}.png'),
        );
      });
    }
  });
}
