import 'dart:io';
import 'dart:math';

import '../data/db/database.dart';

/// A short id for this install, e.g. `mac-3f9a1c2e`. Made once and kept in
/// the settings table; every synced edit carries it (BUILD-PLAN §1.2).
Future<String> loadDeviceId(
  AppDatabase db, {
  Random? random,
  String? platform,
}) async {
  const key = 'deviceId';
  final row = await (db.select(
    db.settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull();
  if (row != null) return row.value;

  final r = random ?? Random.secure();
  final hex = List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
  final id = '${platform ?? _platformName()}-$hex';
  await db
      .into(db.settings)
      .insert(SettingsCompanion.insert(key: key, value: id));
  return id;
}

String _platformName() {
  if (Platform.isMacOS) return 'mac';
  if (Platform.isIOS) return 'ipad';
  if (Platform.isAndroid) return 'android';
  return Platform.operatingSystem;
}
