/// The JSON sync files: `settings.json`, `days/…json`, `weeks/…json`
/// (BUILD-PLAN §2.2, docs/SYNC-FORMAT.md).
///
/// ```json
/// {
///   "format": "journalplan.day",
///   "version": 1,
///   "date": "2026-12-03",
///   "items": {
///     "todos": [ { "id": "…", "text": "…", "updatedAt": "…", "deviceId": "…" } ],
///     "mood": { "value": 4, "updatedAt": "…", "deviceId": "…" }
///   }
/// }
/// ```
///
/// Under `items`, a list is a *collection* of items, each with an `id`; a
/// map with an `updatedAt` is a *single item* (a week's plan, the day's
/// mood). Every item carries its own `updatedAt` (HLC) and `deviceId`, which
/// is what lets sync keep the newer edit per item rather than per file.
///
/// This layer knows nothing about tables: it reads and writes the shape,
/// keeps keys it doesn't know (top level, under `items`, inside items),
/// and writes them back in a stable order so unchanged content gives
/// unchanged bytes.
library;

import 'dart:convert';

const settingsFormat = 'journalplan.settings';
const dayFormat = 'journalplan.day';
const weekFormat = 'journalplan.week';

/// The format version this build writes.
const syncFormatVersion = 1;

typedef Item = Map<String, Object?>;

class SyncDoc {
  SyncDoc({
    required this.format,
    this.version = syncFormatVersion,
    Map<String, Object?>? header,
    Map<String, Object?>? items,
  }) : header = header ?? {},
       items = items ?? {};

  final String format;

  /// The version the file was written with; a newer file keeps its number
  /// when an older build rewrites it.
  final int version;

  /// Top-level keys besides `format`, `version` and `items`: `date`,
  /// `isoWeek`, and any unknown ones.
  final Map<String, Object?> header;

  /// Collections (lists of items) and single items, by name.
  final Map<String, Object?> items;

  /// The items of collection [name]; empty if absent or not a list.
  List<Item> collection(String name) => [
    for (final e in (items[name] is List ? items[name] as List : const []))
      if (e is Map) e.cast<String, Object?>(),
  ];

  /// Single item [name], if present and well formed.
  Item? single(String name) {
    final v = items[name];
    return v is Map && v['updatedAt'] is String
        ? v.cast<String, Object?>()
        : null;
  }
}

/// Pretty JSON with a fixed key order: `format`, `version`, the header,
/// then `items`. Inside items, keys keep the order they were given in.
String encodeSyncDoc(SyncDoc doc) {
  final out = <String, Object?>{
    'format': doc.format,
    'version': doc.version < syncFormatVersion
        ? syncFormatVersion
        : doc.version,
    ...doc.header,
    'items': doc.items,
  };
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}

/// Reads a JSON sync file. Throws [FormatException] if it isn't JSON, isn't
/// an object, or is another format than [format].
SyncDoc decodeSyncDoc(String text, {required String format}) {
  if (text.startsWith('﻿')) text = text.substring(1);
  final Object? json = jsonDecode(text);
  if (json is! Map) throw const FormatException('Sync file is not an object');
  final m = json.cast<String, Object?>();
  final f = m['format'];
  if (f != format) throw FormatException('Expected $format, found $f');
  final v = m['version'];
  final items = m['items'];
  if (items != null && items is! Map) {
    throw const FormatException('"items" is not an object');
  }
  return SyncDoc(
    format: format,
    version: v is int ? v : syncFormatVersion,
    header: {
      for (final e in m.entries)
        if (e.key != 'format' && e.key != 'version' && e.key != 'items')
          e.key: e.value,
    },
    items: items == null ? {} : (items as Map).cast<String, Object?>(),
  );
}
