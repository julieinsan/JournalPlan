import 'dart:async';
import 'dart:convert';

import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;

import '../core/oauth_config.dart';
import 'auth_service.dart';

/// macOS sign-in: the browser opens Google's consent page and redirects back
/// to a one-off server on 127.0.0.1 (OAuth "loopback" flow for desktop apps).
/// The refresh token is kept in the keychain so later launches sign in
/// silently.
class DesktopAuthService extends AuthService {
  DesktopAuthService({
    required OAuthConfig config,
    required this._store,
    required this._openBrowser,
    http.Client Function()? httpClient,
  }) : _clientId = ClientId(config.desktopClientId, config.desktopClientSecret),
       _newHttp = httpClient ?? http.Client.new;

  final ClientId _clientId;
  final TokenStore _store;
  final Future<void> Function(Uri url) _openBrowser;
  final http.Client Function() _newHttp;

  static const credentialsKey = 'google.desktop.credentials';
  static const emailKey = 'google.desktop.email';

  AccessCredentials? _credentials;
  AutoRefreshingAuthClient? _client;
  StreamSubscription<AccessCredentials>? _updates;

  @override
  Future<void> restore() async {
    try {
      final raw = await _store.read(credentialsKey);
      if (raw == null) return emit(const SignedOut());
      _credentials = AccessCredentials.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
      if (_credentials!.refreshToken == null) return emit(const SignedOut());
      emit(SignedIn(email: await _store.read(emailKey)));
    } on Object catch (e) {
      emit(SignedOut(error: 'Could not read saved sign-in ($e).'));
    }
  }

  @override
  Future<void> signIn() async {
    final http0 = _newHttp();
    try {
      final creds = await obtainAccessCredentialsViaUserConsent(
        _clientId,
        const [driveFileScope],
        http0,
        (url) => _openBrowser(Uri.parse(url)),
        customPostAuthPage: _doneHtml,
      );
      await _save(creds);
      final email = await _fetchEmail(creds, http0);
      if (email != null) await _store.write(emailKey, email);
      _resetClient();
      emit(SignedIn(email: email));
    } on UserConsentException catch (e) {
      emit(SignedOut(error: 'Sign-in was cancelled (${e.message}).'));
    } on Object catch (e) {
      emit(SignedOut(error: 'Sign-in failed: $e'));
    } finally {
      http0.close();
    }
  }

  @override
  Future<void> signOut() async {
    _resetClient();
    _credentials = null;
    await _store.delete(credentialsKey);
    await _store.delete(emailKey);
    emit(const SignedOut());
  }

  @override
  http.Client client() {
    final creds = _credentials;
    if (creds == null) throw StateError('Not signed in');
    if (_client != null) return _client!;
    final c = autoRefreshingClient(_clientId, creds, _newHttp());
    _updates = c.credentialUpdates.listen(_save);
    return _client = c;
  }

  Future<void> _save(AccessCredentials c) async {
    // Google omits the refresh token on refresh responses; keep the old one.
    final merged = c.refreshToken != null || _credentials == null
        ? c
        : AccessCredentials(
            c.accessToken,
            _credentials!.refreshToken,
            c.scopes,
            idToken: c.idToken,
          );
    _credentials = merged;
    await _store.write(credentialsKey, jsonEncode(merged.toJson()));
  }

  void _resetClient() {
    _updates?.cancel();
    _updates = null;
    _client?.close();
    _client = null;
  }

  /// Drive's `about` works with any Drive scope, so no extra "email" scope
  /// is needed just to show who is signed in.
  Future<String?> _fetchEmail(AccessCredentials c, http.Client base) async {
    try {
      final res = await authenticatedClient(base, c).get(
        Uri.parse(
          'https://www.googleapis.com/drive/v3/about?fields=user(emailAddress)',
        ),
      );
      if (res.statusCode != 200) return null;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return (json['user'] as Map<String, dynamic>?)?['emailAddress']
          as String?;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _resetClient();
    await super.dispose();
  }

  static const _doneHtml = '''
<!doctype html><html><head><meta charset="utf-8"><title>JournalPlan</title>
<style>body{font:16px -apple-system,sans-serif;background:#FAF8F3;color:#2C2C2A;
display:flex;align-items:center;justify-content:center;height:90vh}</style></head>
<body><p>Signed in. You can close this tab and go back to JournalPlan.</p></body></html>''';
}
