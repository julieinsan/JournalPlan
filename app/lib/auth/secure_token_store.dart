import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_service.dart';

/// Keychain (macOS, iPadOS) or Android Keystore-backed storage.
///
/// On macOS this uses the legacy login keychain rather than the data
/// protection keychain: the latter needs the `keychain-access-groups`
/// entitlement, which with a free Apple account ties the build to one Mac
/// (see docs/decisions/S2-macos-sign-in.md).
class SecureTokenStore implements TokenStore {
  SecureTokenStore()
    : _storage = Platform.isMacOS
          ? const FlutterSecureStorage(
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            )
          : const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}
