import 'dart:convert';

import '../db/database.dart';

/// Preferences kept on this device only (the `settings` table, JSON
/// values). Synced settings (the habit library, reminder times) go to
/// `settings.json` in Drive from M1.6; a mute switch is per device, so the
/// Mac can stay quiet while the phone chimes.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  /// Chime when the week's habit grid completes. On by default.
  static const weekChimeKey = 'habits.weekChime';

  Stream<bool> watchBool(String key, {required bool fallback}) =>
      (_db.select(_db.settings)..where((s) => s.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => _bool(row, fallback));

  Future<bool> getBool(String key, {required bool fallback}) async => _bool(
    await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull(),
    fallback,
  );

  Future<void> setBool(String key, bool value) => _db
      .into(_db.settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(key: key, value: jsonEncode(value)),
      );

  static bool _bool(Setting? row, bool fallback) {
    if (row == null) return fallback;
    try {
      final v = jsonDecode(row.value);
      return v is bool ? v : fallback;
    } on FormatException {
      return fallback;
    }
  }
}
