/// Google OAuth client IDs, passed in at build time with
/// `--dart-define-from-file=../config/google_oauth.json` (the run scripts do
/// this). Nothing here is secret enough to need hiding from the app binary:
/// installed-app client secrets are not confidential by Google's own design.
class OAuthConfig {
  const OAuthConfig({
    required this.androidClientId,
    required this.iosClientId,
    required this.webClientId,
    required this.desktopClientId,
    required this.desktopClientSecret,
  });

  const OAuthConfig.fromEnvironment()
    : androidClientId = const String.fromEnvironment('android_client_id'),
      iosClientId = const String.fromEnvironment('ios_client_id'),
      webClientId = const String.fromEnvironment('web_client_id'),
      desktopClientId = const String.fromEnvironment('desktop_client_id'),
      desktopClientSecret = const String.fromEnvironment(
        'desktop_client_secret',
      );

  final String androidClientId;
  final String iosClientId;

  /// The "server" client: Android's Credential Manager needs it as
  /// `serverClientId` to issue tokens.
  final String webClientId;
  final String desktopClientId;
  final String desktopClientSecret;

  /// True when the app was built without the OAuth config (e.g. a bare
  /// `flutter run`), so sign-in can explain what's missing.
  bool get isMissing => webClientId.isEmpty;
}

/// The only Drive scope the app asks for: files this app created.
const driveFileScope = 'https://www.googleapis.com/auth/drive.file';
