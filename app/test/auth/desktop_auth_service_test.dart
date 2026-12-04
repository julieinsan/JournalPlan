import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:journalplan/auth/auth_service.dart';
import 'package:journalplan/auth/desktop_auth_service.dart';
import 'package:journalplan/core/oauth_config.dart';

const _config = OAuthConfig(
  androidClientId: 'a',
  iosClientId: 'i',
  webClientId: 'w',
  desktopClientId: 'd',
  desktopClientSecret: 's',
);

String _creds({String? refresh = 'refresh-1'}) => jsonEncode(
  AccessCredentials(
    AccessToken('Bearer', 'access-1', DateTime.utc(2030)),
    refresh,
    const [driveFileScope],
  ).toJson(),
);

void main() {
  late InMemoryTokenStore store;
  late DesktopAuthService auth;
  late List<Uri> opened;

  setUp(() {
    store = InMemoryTokenStore();
    opened = [];
    auth = DesktopAuthService(
      config: _config,
      store: store,
      openBrowser: (u) async => opened.add(u),
    );
  });
  tearDown(() => auth.dispose());

  test('starts unknown', () {
    expect(auth.state, isA<AuthUnknown>());
  });

  test('restore with nothing stored → signed out, no browser', () async {
    await auth.restore();
    expect(auth.state, isA<SignedOut>());
    expect(opened, isEmpty);
  });

  test(
    'restore with stored credentials → signed in with the saved email',
    () async {
      store.values[DesktopAuthService.credentialsKey] = _creds();
      store.values[DesktopAuthService.emailKey] = 'julie@example.com';
      await auth.restore();
      expect(auth.state, isA<SignedIn>());
      expect((auth.state as SignedIn).email, 'julie@example.com');
      expect(auth.client(), isNotNull);
    },
  );

  test('credentials without a refresh token are not enough', () async {
    store.values[DesktopAuthService.credentialsKey] = _creds(refresh: null);
    await auth.restore();
    expect(auth.state, isA<SignedOut>());
  });

  test('corrupt stored credentials → signed out with an explanation', () async {
    store.values[DesktopAuthService.credentialsKey] = '{not json';
    await auth.restore();
    expect((auth.state as SignedOut).error, contains('saved sign-in'));
  });

  test('sign out forgets the tokens', () async {
    store.values[DesktopAuthService.credentialsKey] = _creds();
    store.values[DesktopAuthService.emailKey] = 'julie@example.com';
    await auth.restore();
    await auth.signOut();
    expect(auth.state, isA<SignedOut>());
    expect(store.values, isEmpty);
    expect(() => auth.client(), throwsStateError);
  });

  test('rejected tokens sign out and say why', () async {
    store.values[DesktopAuthService.credentialsKey] = _creds();
    await auth.restore();
    await auth.handleRejectedTokens();
    expect((auth.state as SignedOut).error, contains('sign in again'));
    expect(store.values, isEmpty);
  });

  test('client() before sign-in throws', () {
    expect(() => auth.client(), throwsStateError);
  });

  test('states stream reports each change', () async {
    final seen = <Type>[];
    final sub = auth.states.listen((s) => seen.add(s.runtimeType));
    store.values[DesktopAuthService.credentialsKey] = _creds();
    await auth.restore();
    await auth.signOut();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(seen, [SignedIn, SignedOut]);
  });
}
