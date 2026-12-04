import 'dart:async';

import 'package:http/http.dart' as http;

/// Where sign-in stands. The router sends [SignedOut] to the sign-in screen.
sealed class AuthState {
  const AuthState();
}

/// Before [AuthService.restore] has finished.
class AuthUnknown extends AuthState {
  const AuthUnknown();
}

class SignedOut extends AuthState {
  const SignedOut({this.error});

  /// Why the last attempt failed, in words for the sign-in screen.
  final String? error;
}

class SignedIn extends AuthState {
  const SignedIn({this.email});
  final String? email;
}

/// Google sign-in with the `drive.file` scope. One implementation per
/// platform family: browser loopback on macOS, `google_sign_in` on Android
/// and iPad. Tokens live in Keychain / Android Keystore, never in the DB.
abstract class AuthService {
  final _states = StreamController<AuthState>.broadcast();
  AuthState _state = const AuthUnknown();

  AuthState get state => _state;
  Stream<AuthState> get states => _states.stream;

  /// For implementations: publish a new state.
  void emit(AuthState s) {
    _state = s;
    _states.add(s);
  }

  /// Signs in silently from stored tokens, without any UI. Ends in
  /// [SignedIn] or [SignedOut].
  Future<void> restore();

  /// Interactive sign-in (browser on Mac, system sheet on phone and iPad).
  Future<void> signIn();

  /// Forgets this device's tokens. Drive data is untouched.
  Future<void> signOut();

  /// An HTTP client that adds a fresh access token to every request.
  /// Throws [StateError] when signed out.
  http.Client client();

  /// Called when Drive rejects the tokens (revoked access, password change),
  /// so the app returns to the sign-in screen instead of failing quietly.
  Future<void> handleRejectedTokens() async {
    await signOut();
    emit(const SignedOut(error: 'Google asked to sign in again.'));
  }

  Future<void> dispose() => _states.close();
}

/// Small, injectable key/value store for tokens.
abstract interface class TokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class InMemoryTokenStore implements TokenStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}
