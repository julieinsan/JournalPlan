import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/app.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';
import 'package:journalplan/data/repositories/todo_repository.dart';
import 'package:journalplan/features/sync/sync_status.dart';
import 'package:journalplan/sync/drive/fake_drive_gateway.dart';
import 'package:journalplan/sync/paths.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_auth.dart';
import '../../support/test_db.dart';

/// Thursday 3 Dec 2026, 21:00.
final _now = DateTime(2026, 12, 3, 21);
const _today = '2026-12-03';

Future<(AppDatabase, FakeDriveGateway)> _pump(
  WidgetTester tester, {
  FakeDriveGateway? drive,
  Future<void> Function(AppDatabase db)? seed,
  Size size = const Size(1280, 1400),
}) async {
  final db = widgetTestDatabase(tester);
  final g = drive ?? FakeDriveGateway();
  if (seed != null) await tester.runAsync(() => seed(db));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hlcProvider.overrideWithValue(Hlc('mac-0001', now: () => _now)),
        clockProvider.overrideWithValue(() => _now),
        authServiceProvider.overrideWithValue(FakeAuthService()),
        driveGatewayProvider.overrideWithValue(g),
      ],
      child: const JournalPlanApp(),
    ),
  );
  await tester.pumpAndSettle();
  return (db, g);
}

void main() {
  setUpAll(() => initializeDateFormatting());

  test('labels', () {
    expect(deviceLabel('mac-1a2b'), 'Mac');
    expect(deviceLabel('ipad-1a2b'), 'iPad');
    expect(deviceLabel('android-1a2b'), 'phone');
    final now = DateTime(2026, 12, 3, 21);
    expect(sinceLabel(now, now), 'just now');
    expect(sinceLabel(DateTime(2026, 12, 3, 20, 55), now), '5 min ago');
    expect(sinceLabel(DateTime(2026, 12, 3, 14, 5), now), 'at 14:05');
    expect(sinceLabel(DateTime(2026, 12, 1, 14, 5), now), 'on Dec 1');
  });

  testWidgets('syncs on launch and says so', (tester) async {
    final (_, drive) = await _pump(
      tester,
      seed: (db) => TodoRepository(
        db,
        Hlc('mac-0001', now: () => _now),
        now: () => _now,
      ).add(_today, 'Already here'),
    );
    expect(find.text('Synced just now'), findsOneWidget);
    expect(drive.readText(dayFilePath(_today)), contains('Already here'));
  });

  testWidgets('an edit is uploaded once it settles for 5 seconds', (
    tester,
  ) async {
    final (_, drive) = await _pump(tester);
    await tester.tap(find.byKey(const Key('todo-add')));
    await tester.enterText(find.byKey(const Key('todo-add')), 'Post it');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('1 waiting to sync'), findsOneWidget);
    expect(drive.readText(dayFilePath(_today)), isNull);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(drive.readText(dayFilePath(_today)), contains('Post it'));
    expect(find.text('Synced just now'), findsOneWidget);
  });

  testWidgets('offline: the details sheet says edits wait, Sync now retries', (
    tester,
  ) async {
    final drive = FakeDriveGateway()
      ..faultBefore = (_) => const SocketException('no route');
    await _pump(tester, drive: drive);
    expect(find.text('Offline'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sync-status')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sync-headline')), findsOneWidget);
    expect(find.text('Offline'), findsNWidgets(2));
    expect(find.textContaining('no route'), findsOneWidget);

    drive.faultBefore = null;
    await tester.tap(find.byKey(const Key('sync-now')));
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsOneWidget);
  });

  testWidgets('a synced journal edit replaces untouched text', (tester) async {
    final (db, _) = await _pump(
      tester,
      seed: (db) => JournalRepository(
        db,
        Hlc('mac-0001', now: () => _now),
      ).save(_today, 'Mine'),
    );
    final body = find.byKey(const Key('journal-body'));
    expect(tester.widget<TextField>(body).controller!.text, 'Mine');

    // What the sync engine does when the iPad's version arrives.
    await tester.runAsync(
      () =>
          (db.update(db.journalEntries)
                ..where((e) => e.id.equals(JournalRepository.entryId(_today))))
              .write(
                const JournalEntriesCompanion(
                  bodyMarkdown: Value('Mine, and the iPad’s line'),
                  updatedAt: Value('2026-12-03T21:00:01.000Z-0000-ipad-0002'),
                  deviceId: Value('ipad-0002'),
                ),
              ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(body).controller!.text,
      'Mine, and the iPad’s line',
    );
  });

  testWidgets('conflict banner opens the merge view; keep both resolves it', (
    tester,
  ) async {
    final (db, _) = await _pump(
      tester,
      seed: (db) async {
        final repo = JournalRepository(
          db,
          Hlc('mac-0001', now: () => _now),
          now: () => _now,
        );
        final base = await repo.save(_today, 'Mac words');
        await (db.update(
          db.journalEntries,
        )..where((e) => e.id.equals(JournalRepository.entryId(_today)))).write(
          const JournalEntriesCompanion(
            bodyMarkdown: Value('iPad words'),
            updatedAt: Value('2026-12-03T21:00:01.000Z-0000-ipad-0002'),
            deviceId: Value('ipad-0002'),
          ),
        );
        await repo.save(_today, 'Mac words, more', basedOn: base);
      },
    );
    expect(find.byKey(const Key('journal-conflict-banner')), findsOneWidget);
    expect(find.textContaining('also edited on the iPad'), findsOneWidget);

    await tester.tap(find.byKey(const Key('journal-conflict-open')));
    await tester.pumpAndSettle();
    expect(find.text('Mac words, more'), findsOneWidget);
    expect(find.text('iPad words'), findsOneWidget);

    await tester.tap(find.byKey(const Key('merge-keep-both')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing left to merge.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('merge-done')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('journal-conflict-banner')), findsNothing);
    final stored = await tester.runAsync(
      () => JournalRepository(db, Hlc('read')).body(_today),
    );
    expect(stored, 'Mac words, more\n\niPad words');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('journal-body')))
          .controller!
          .text,
      'Mac words, more\n\niPad words',
    );
  });
}
