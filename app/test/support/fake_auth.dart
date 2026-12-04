import 'package:http/http.dart' as http;
import 'package:journalplan/auth/auth_service.dart';
import 'package:journalplan/core/oauth_config.dart';

/// Non-empty client IDs so screens behave as in a real build.
const testOAuthConfig = OAuthConfig(
  androidClientId: 'android-id',
  iosClientId: 'ios-id',
  webClientId: 'web-id',
  desktopClientId: 'desktop-id',
  desktopClientSecret: 'secret',
);

/// AuthService that never touches Google. [restoreTo] is what a silent
/// restore ends in; [signInTo] what the sign-in button ends in.
class FakeAuthService extends AuthService {
  FakeAuthService({
    this.restoreTo = const SignedIn(email: 'julie@example.com'),
    this.signInTo = const SignedIn(email: 'julie@example.com'),
  });

  AuthState restoreTo;
  AuthState signInTo;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  Future<void> restore() async => emit(restoreTo);

  @override
  Future<void> signIn() async {
    signInCalls++;
    emit(signInTo);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    emit(const SignedOut());
  }

  @override
  http.Client client() => throw UnimplementedError('use a fake DriveGateway');
}
