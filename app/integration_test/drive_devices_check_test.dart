// Spike S1 / M1.1 "done when" check, run on the Mac with its saved sign-in:
// there is exactly one JournalPlan folder, and it holds a devices/ file from
// every device that ran the Drive check.
//
//   cd app && flutter test integration_test/drive_devices_check_test.dart -d macos \
//     --dart-define-from-file=../config/google_oauth.json
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:integration_test/integration_test.dart';
import 'package:journalplan/auth/auth_service.dart';
import 'package:journalplan/auth/desktop_auth_service.dart';
import 'package:journalplan/auth/secure_token_store.dart';
import 'package:journalplan/core/oauth_config.dart';
import 'package:journalplan/sync/drive/google_drive_gateway.dart';

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final auth = DesktopAuthService(
    config: const OAuthConfig.fromEnvironment(),
    store: SecureTokenStore(),
    openBrowser: (_) async => throw StateError('Sign in in the Mac app first.'),
  );
  await auth.restore();

  test('one JournalPlan folder, with every device in devices/', () async {
    expect(auth.state, isA<SignedIn>());
    final client = auth.client();

    final roots = await drive.DriveApi(client).files.list(
      q:
          "name = 'JournalPlan' and 'root' in parents and trashed = false "
          "and mimeType = 'application/vnd.google-apps.folder'",
      $fields: 'files(id,createdTime)',
    );
    final rootCount = roots.files?.length ?? 0;
    // ignore: avoid_print
    print('JournalPlan folders in My Drive: $rootCount');
    expect(rootCount, 1);

    final gateway = GoogleDriveGateway(client);
    final devices = await gateway.ensureFolder('devices');
    final notes = <String>[];
    for (final e in await gateway.list(devices)) {
      final d = await gateway.download(e.id);
      final json = jsonDecode(utf8.decode(d.bytes)) as Map<String, dynamic>;
      notes.add(
        '${json['deviceId']} (${json['platform']}) at ${json['writtenAt']}',
      );
    }
    notes.sort();
    // ignore: avoid_print
    print('devices/:\n  ${notes.join('\n  ')}');
    for (final platform in ['macos', 'android', 'ios']) {
      expect(
        notes.any((n) => n.contains('($platform)')),
        isTrue,
        reason: 'no devices/ file from $platform',
      );
    }
  });
}
