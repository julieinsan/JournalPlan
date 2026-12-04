// Runs the DriveGateway contract against real Google Drive, in a
// `JournalPlan-test/` folder, using the Mac's saved sign-in.
//
//   ./scripts/test.sh --drive
//
// Sign in once in the Mac app first; this test reads the same keychain entry.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:journalplan/auth/auth_service.dart';
import 'package:journalplan/auth/desktop_auth_service.dart';
import 'package:journalplan/auth/secure_token_store.dart';
import 'package:journalplan/core/oauth_config.dart';
import 'package:journalplan/sync/drive/google_drive_gateway.dart';

import '../test/sync/drive/drive_gateway_contract.dart';

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final auth = DesktopAuthService(
    config: const OAuthConfig.fromEnvironment(),
    store: SecureTokenStore(),
    openBrowser: (_) async =>
        throw StateError('Not signed in: sign in in the Mac app first.'),
  );
  await auth.restore();

  test('signed in on this Mac', () {
    expect(
      auth.state,
      isA<SignedIn>(),
      reason: 'Sign in once in the JournalPlan Mac app, then rerun.',
    );
  });

  if (auth.state is SignedIn) {
    // Two gateways, each with its own folder cache: like two devices.
    driveGatewayContract('real Drive', () async {
      final client = auth.client();
      return (
        GoogleDriveGateway(client, rootName: 'JournalPlan-test'),
        GoogleDriveGateway(client, rootName: 'JournalPlan-test'),
      );
    });
  }
}
