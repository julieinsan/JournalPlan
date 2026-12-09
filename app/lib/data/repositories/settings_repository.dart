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

  /// The weekly setup in progress, so it can be resumed after leaving it
  /// or closing the app. Per device: a half-made plan isn't synced.
  static const weekSetupDraftKey = 'weekSetup.draft';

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

  /// The decoded JSON value of [key]; null if unset or unreadable.
  Stream<Object?> watchJson(String key) => (_db.select(
    _db.settings,
  )..where((s) => s.key.equals(key))).watchSingleOrNull().map(_json);

  Future<Object?> getJson(String key) async => _json(
    await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull(),
  );

  Future<void> setJson(String key, Object? value) => _db
      .into(_db.settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(key: key, value: jsonEncode(value)),
      );

  Future<void> remove(String key) =>
      (_db.delete(_db.settings)..where((s) => s.key.equals(key))).go();

  static Object? _json(Setting? row) {
    if (row == null) return null;
    try {
      return jsonDecode(row.value);
    } on FormatException {
      return null;
    }
  }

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
