import 'dart:async';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../core/oauth_config.dart';
import 'auth_service.dart';

/// Android and iPad sign-in through the system account sheet
/// (`google_sign_in` 7). The platform keeps the tokens; we only ask it for a
/// fresh access token when a request needs one.
class MobileAuthService extends AuthService {
  MobileAuthService({required this._config, GoogleSignIn? signIn})
    : _signIn = signIn ?? GoogleSignIn.instance;

  final OAuthConfig _config;
  final GoogleSignIn _signIn;
  GoogleSignInAccount? _account;
  Future<void>? _init;

  static const _scopes = [driveFileScope];

  Future<void> _ensureInit() => _init ??= _signIn.initialize(
    clientId: Platform.isIOS ? _config.iosClientId : null,
    serverClientId: _config.webClientId,
  );

  @override
  Future<void> restore() async {
    try {
      await _ensureInit();
      final account = await _signIn.attemptLightweightAuthentication();
      if (account == null) return emit(const SignedOut());
      // Signed in to Google, but has Drive access been granted on this device?
      final authz = await account.authorizationClient.authorizationForScopes(
        _scopes,
      );
      if (authz == null) return emit(const SignedOut());
      _account = account;
      emit(SignedIn(email: account.email));
    } on Object catch (e) {
      emit(SignedOut(error: _describe(e)));
    }
  }

  @override
  Future<void> signIn() async {
    try {
      await _ensureInit();
      final account = await _signIn.authenticate(scopeHint: _scopes);
      await account.authorizationClient.authorizeScopes(_scopes);
      _account = account;
      emit(SignedIn(email: account.email));
    } on Object catch (e) {
      emit(SignedOut(error: _describe(e)));
    }
  }

  @override
  Future<void> signOut() async {
    _account = null;
    try {
      await _ensureInit();
      await _signIn.signOut();
    } finally {
      emit(const SignedOut());
    }
  }

  @override
  http.Client client() {
    final account = _account;
    if (account == null) throw StateError('Not signed in');
    return _HeaderClient(
      () => account.authorizationClient.authorizationHeaders(_scopes),
    );
  }

  static String _describe(Object e) => switch (e) {
    GoogleSignInException(code: GoogleSignInExceptionCode.canceled) =>
      'Sign-in was cancelled.',
    GoogleSignInException(:final code, :final description) =>
      'Sign-in failed (${code.name}${description == null ? '' : ': $description'}).',
    _ => 'Sign-in failed: $e',
  };
}

/// Adds the platform's current access token to each request. Tokens are
/// reused for 45 minutes (they last 60) to avoid a platform call per request.
class _HeaderClient extends http.BaseClient {
  _HeaderClient(this._headers);

  final Future<Map<String, String>?> Function() _headers;
  final _inner = http.Client();
  Map<String, String>? _cached;
  DateTime _fetchedAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_cached == null ||
        DateTime.now().difference(_fetchedAt) > const Duration(minutes: 45)) {
      _cached = await _headers();
      _fetchedAt = DateTime.now();
    }
    final h = _cached;
    if (h == null) throw StateError('Drive access is no longer granted');
    request.headers.addAll(h);
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
