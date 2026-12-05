import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:journalplan/app/providers.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/app/theme.dart';
import 'package:journalplan/auth/auth_providers.dart';
import 'package:journalplan/data/db/database.dart';
import 'package:journalplan/features/settings/settings_screen.dart';
import 'package:journalplan/sync/drive/fake_drive_gateway.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_db.dart';

import '../../support/fake_auth.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  testWidgets('Drive check writes this device and lists the others', (
    tester,
  ) async {
    final db = widgetTestDatabase(tester);
    await db
        .into(db.settings)
        .insert(
          SettingsCompanion.insert(key: 'deviceId', value: 'mac-11111111'),
        );

    // Another device has already checked in.
    final drive = FakeDriveGateway();
    final phone = drive.peer();
    final folder = await phone.ensureFolder('devices');
    await phone.upload(
      folderId: folder,
      name: 'android-22222222.json',
      bytes: Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'deviceId': 'android-22222222',
            'platform': 'android',
            'writtenAt': '2026-12-03T09:00:00Z',
          }),
        ),
      ),
    );

    final auth = FakeAuthService();
    await auth.restore();
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          hlcProvider.overrideWithValue(Hlc('test-0001')),
          authServiceProvider.overrideWithValue(auth),
          driveGatewayProvider.overrideWithValue(drive),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('run-drive-check')));
    await tester.pumpAndSettle();

    expect(find.text('mac-11111111 (this device)'), findsOneWidget);
    expect(find.text('android-22222222'), findsOneWidget);
    // And the phone can now see the Mac's file.
    expect(await phone.find(folder, 'mac-11111111.json'), isNotNull);

    // Running again updates the same file instead of adding a second one.
    await tester.tap(find.byKey(const Key('run-drive-check')));
    await tester.pumpAndSettle();
    expect(await phone.list(folder), hasLength(2));
  });
}
