import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/device_id.dart';
import 'package:journalplan/data/db/database.dart';

void main() {
  test('device id is made once and then kept', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final first = await loadDeviceId(db, random: Random(1), platform: 'mac');
    final second = await loadDeviceId(db, random: Random(2), platform: 'mac');
    expect(first, matches(RegExp(r'^mac-[0-9a-f]{8}$')));
    expect(second, first);
  });
}
