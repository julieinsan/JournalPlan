import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:journalplan/widgets/ink_checkbox.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_auth.dart';
import '../../support/test_db.dart';

/// The clock the app sees; tests move it.
late DateTime _now;

class _Harness {
  _Harness(this.db, this.repo);
  final AppDatabase db;
  final TodoRepository repo;
}

/// Thursday 3 Dec 2026, 09:00, unless [now] says otherwise. [seed] runs
/// against the database before the app starts (as if from earlier days).
Future<_Harness> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 1000),
  DateTime? now,
  Future<void> Function(TodoRepository repo)? seed,
}) async {
  _now = now ?? DateTime(2026, 12, 3, 9);
  final db = widgetTestDatabase(tester);
  final hlc = Hlc('test-0001', now: () => _now);
  final seedRepo = TodoRepository(db, hlc, now: () => _now);
  if (seed != null) await tester.runAsync(() => seed(seedRepo));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hlcProvider.overrideWithValue(hlc),
        clockProvider.overrideWithValue(() => _now),
        authServiceProvider.overrideWithValue(FakeAuthService()),
      ],
      child: const JournalPlanApp(themeMode: ThemeMode.light),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(db, seedRepo);
}

Finder get _addField => find.byKey(const Key('todo-add'));

Future<void> _addTodo(WidgetTester tester, String text) async {
  await tester.tap(_addField);
  await tester.enterText(_addField, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// The to-do texts in the card, top to bottom.
List<String> _visibleTodos(WidgetTester tester) {
  final boxes = tester.widgetList<InkCheckbox>(find.byType(InkCheckbox));
  final labels = [for (final b in boxes) b.semanticLabel];
  labels.sort(
    (a, b) => tester
        .getTopLeft(find.text(a))
        .dy
        .compareTo(tester.getTopLeft(find.text(b)).dy),
  );
  return labels;
}

Finder _checkbox(String text) =>
    find.byWidgetPredicate((w) => w is InkCheckbox && w.semanticLabel == text);

Future<void> _menu(WidgetTester tester, String todo, String item) async {
  await tester.tap(find.byTooltip('More for “$todo”'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('add with Enter; focus stays for the next one', (tester) async {
    await _pump(tester);
    expect(find.text('Nothing planned yet.'), findsOneWidget);

    await _addTodo(tester, 'Call mum');
    expect(find.text('Call mum'), findsOneWidget);
    expect(tester.widget<TextField>(_addField).controller!.text, isEmpty);
    final focus = FocusManager.instance.primaryFocus;
    expect(focus?.debugLabel, 'todo-add');

    await tester.enterText(_addField, 'Book dentist');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_visibleTodos(tester), ['Call mum', 'Book dentist']);
    expect(find.text('0 of 2 done'), findsOneWidget);
    // The week strip marks today as having open to-dos.
    expect(
      find.bySemanticsLabel('Today, Thursday, December 3, 2026, 2 open to-dos'),
      findsOneWidget,
    );
  });

  testWidgets('check off fills with ink over ~250 ms', (tester) async {
    await _pump(tester);
    await _addTodo(tester, 'Water plants');

    await tester.tap(_checkbox('Water plants'));
    await tester.pump(); // DB write
    await tester.pump(); // stream → rebuild, animation starts
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.state<InkCheckboxState>(_checkbox('Water plants')).fill;
    expect(mid, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(tester.state<InkCheckboxState>(_checkbox('Water plants')).fill, 1);
    expect(find.text('1 of 1 done'), findsOneWidget);
    final style = tester.widget<Text>(find.text('Water plants')).style;
    final inherited = DefaultTextStyle.of(
      tester.element(find.text('Water plants')),
    ).style.merge(style);
    expect(inherited.decoration, TextDecoration.lineThrough);
  });

  testWidgets('reduce motion: the box fills at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester);
    await _addTodo(tester, 'Stretch');

    await tester.tap(_checkbox('Stretch'));
    await tester.pump();
    await tester.pump();
    expect(tester.state<InkCheckboxState>(_checkbox('Stretch')).fill, 1);
  });

  testWidgets('reorder by long-press drag on touch', (tester) async {
    await _pump(tester, size: const Size(412, 1400));
    for (final t in ['one', 'two', 'three']) {
      await _addTodo(tester, t);
    }
    expect(_visibleTodos(tester), ['one', 'two', 'three']);

    final start = tester.getCenter(find.text('one'));
    final gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    final rowHeight =
        tester.getTopLeft(find.text('two')).dy -
        tester.getTopLeft(find.text('one')).dy;
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, rowHeight * 2.2 / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_visibleTodos(tester), ['two', 'three', 'one']);
  });

  testWidgets('reorder by the drag handle on Mac', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await _pump(tester);
      for (final t in ['one', 'two', 'three']) {
        await _addTodo(tester, t);
      }
      final handles = find.byIcon(Icons.drag_indicator);
      expect(handles, findsNWidgets(3));

      final rowHeight =
          tester.getTopLeft(find.text('two')).dy -
          tester.getTopLeft(find.text('one')).dy;
      final gesture = await tester.startGesture(
        tester.getCenter(handles.last),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, -rowHeight * 2.2 / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_visibleTodos(tester), ['three', 'one', 'two']);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('row menu: move, edit, due date, delete and undo', (
    tester,
  ) async {
    await _pump(tester);
    for (final t in ['one', 'two']) {
      await _addTodo(tester, t);
    }

    await _menu(tester, 'one', 'Move down');
    expect(_visibleTodos(tester), ['two', 'one']);

    await _menu(tester, 'two', 'Edit');
    await tester.enterText(find.byKey(const Key('todo-edit')), 'two, edited');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('two, edited'), findsOneWidget);

    // The date picker opens on the selected day; accept it.
    await _menu(tester, 'one', 'Set due date…');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Due today'), findsOneWidget);
    await _menu(tester, 'one', 'Remove due date');
    expect(find.text('Due today'), findsNothing);

    await _menu(tester, 'one', 'Delete');
    expect(_visibleTodos(tester), ['two, edited']);
    expect(find.text('Deleted “one”'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(_visibleTodos(tester), ['two, edited', 'one']);
  });

  testWidgets('swipe left deletes', (tester) async {
    await _pump(tester, size: const Size(412, 1400));
    await _addTodo(tester, 'swipe me');
    await tester.fling(find.text('swipe me'), const Offset(-400, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('swipe me'), findsNothing);
    expect(find.text('Deleted “swipe me”'), findsOneWidget);
  });

  testWidgets('keyboard on Mac: Shift+Tab, Space, Alt+↑, Delete', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await _pump(tester);
      await _addTodo(tester, 'first');
      await _addTodo(tester, 'second');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'todo-add');

      // Back from the field: "second"'s menu, then its checkbox.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pumpAndSettle();
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(
        focused.findAncestorWidgetOfExactType<InkCheckbox>()?.semanticLabel,
        'second',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 done'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
      await tester.pumpAndSettle();
      expect(_visibleTodos(tester), ['second', 'first']);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(_visibleTodos(tester), ['first']);
      expect(find.text('Deleted “second”'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('launch carries yesterday’s open to-dos into today', (
    tester,
  ) async {
    await _pump(
      tester,
      seed: (repo) async {
        await repo.add('2026-12-02', 'from Wednesday');
        await repo.add('2026-12-03', 'Thursday plan');
      },
    );
    expect(_visibleTodos(tester), ['from Wednesday', 'Thursday plan']);
    expect(find.text('Carried from Wed, Dec 2'), findsOneWidget);

    // Wednesday is now empty and, being past, has no add field.
    await tester.tap(find.bySemanticsLabel('Wednesday, December 2, 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing left open on this day.'), findsOneWidget);
    expect(_addField, findsNothing);
    // Back to today with the Today button.
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Thursday, December 3'), findsOneWidget);
  });

  testWidgets('left open overnight: midnight moves the day and carries', (
    tester,
  ) async {
    await _pump(tester);
    await _addTodo(tester, 'late task');

    _now = DateTime(2026, 12, 4, 0, 0, 1);
    await tester.pump(const Duration(hours: 15, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Friday, December 4'), findsOneWidget);
    expect(_visibleTodos(tester), ['late task']);
    expect(find.text('Carried from Thu, Dec 3'), findsOneWidget);
  });

  testWidgets('plan ahead: to-dos on a future day stay there', (tester) async {
    await _pump(tester);
    await tester.tap(find.bySemanticsLabel('Saturday, December 5, 2026'));
    await tester.pumpAndSettle();
    await _addTodo(tester, 'Market');
    expect(find.text('Market'), findsOneWidget);
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Market'), findsNothing);
    expect(
      find.bySemanticsLabel('Saturday, December 5, 2026, 1 open to-do'),
      findsOneWidget,
    );
  });

  testWidgets('with to-dos: tap targets and contrast still pass', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(412, 1400),
      seed: (repo) async {
        await repo.add('2026-12-02', 'carried');
        final t = (await repo.add('2026-12-03', 'due', dueDate: '2026-12-01'))!;
        await repo.add('2026-12-03', 'done one');
        expect(t.dueDate, '2026-12-01');
      },
    );
    expect(find.text('Overdue Tue, Dec 1'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });
}
