import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/oauth_config.dart';
import '../sync/drive/drive_gateway.dart';
import '../sync/drive/google_drive_gateway.dart';
import 'auth_service.dart';
import 'desktop_auth_service.dart';
import 'mobile_auth_service.dart';
import 'secure_token_store.dart';

final oauthConfigProvider = Provider<OAuthConfig>(
  (ref) => const OAuthConfig.fromEnvironment(),
);

/// The platform's sign-in. Tests override this with a fake.
final authServiceProvider = Provider<AuthService>((ref) {
  final config = ref.watch(oauthConfigProvider);
  final AuthService service = Platform.isMacOS
      ? DesktopAuthService(
          config: config,
          store: SecureTokenStore(),
          openBrowser: (url) async {
            await launchUrl(url, mode: LaunchMode.externalApplication);
          },
        )
      : MobileAuthService(config: config);
  ref.onDispose(service.dispose);
  return service;
});

/// Current sign-in state; rebuilds listeners on every change.
final authStateProvider = NotifierProvider<AuthStateNotifier, AuthState>(
  AuthStateNotifier.new,
);

class AuthStateNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    final service = ref.watch(authServiceProvider);
    final sub = service.states.listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return service.state;
  }
}

/// True after "Not now" on the sign-in screen: use the app without Drive
/// for this session. Everything still saves locally.
final offlineModeProvider = NotifierProvider<OfflineMode, bool>(
  OfflineMode.new,
);

class OfflineMode extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool value) => state = value;
}

/// Drive, when signed in; null otherwise.
final driveGatewayProvider = Provider<DriveGateway?>((ref) {
  final state = ref.watch(authStateProvider);
  if (state is! SignedIn) return null;
  return GoogleDriveGateway(ref.read(authServiceProvider).client());
});
