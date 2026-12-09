/// Per-field edit stamps of a `days` row (`days.field_stamps`, schema v3).
library;

import 'dart:convert';

import '../db/database.dart';

/// The `days` fields that sync one by one, in file order.
const dayFields = ['mood', 'gratitude'];

/// Field → HLC stamp for [row]. Rows from before schema v3 have no stamps:
/// every field that has a value counts as stamped with the row's
/// `updatedAt`.
Map<String, String> dayFieldStamps(Day row) {
  final stamps = <String, String>{};
  final raw = row.fieldStamps;
  if (raw != null) {
    try {
      final m = jsonDecode(raw);
      if (m is Map) {
        m.forEach((k, v) {
          if (k is String && v is String) stamps[k] = v;
        });
      }
    } on FormatException {
      // Treated as missing.
    }
  }
  if (raw == null) {
    if (row.mood != null) stamps['mood'] = row.updatedAt;
    if (row.gratitude != null) stamps['gratitude'] = row.updatedAt;
  }
  return stamps;
}

String encodeFieldStamps(Map<String, String> stamps) =>
    jsonEncode({for (final k in stamps.keys.toList()..sort()) k: stamps[k]});
