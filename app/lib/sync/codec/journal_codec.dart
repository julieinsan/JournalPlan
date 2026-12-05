/// Journal entry files: `2026/journal/2026-12-03.md` (BUILD-PLAN §2.2).
///
/// A small YAML front matter, then the Markdown body exactly as typed:
///
/// ```
/// ---
/// format: journalplan.journal
/// version: 1
/// id: "0193a4c2-…"
/// date: "2026-12-03"
/// updatedAt: "2026-12-03T21:04:11.120Z-0000-mac-1a2b"
/// deviceId: "mac-1a2b"
/// audio: []
/// ---
/// Today I finally …
/// ```
///
/// - The body is never reformatted: decode(encode(x)).body == x.body, byte
///   for byte (line endings, trailing spaces, a `---` line inside it).
/// - Strings are written as JSON strings, which are valid YAML
///   double-quoted scalars, so any text survives quoting.
/// - Front matter keys this version doesn't know (from a newer build, or
///   added by hand) are kept verbatim and written back in their place.
/// - `deletedAt` and `conflictOf` are written only when set. A deleted
///   entry keeps its file with an empty body: the app never deletes Drive
///   files, it tombstones them.
///
/// Only the subset of YAML this format needs is read: `key: value` lines,
/// with values that are JSON strings or lists, single-quoted or plain
/// scalars, `null` / `~`, or a block list of `- item` lines.
library;

import 'dart:convert';
import 'dart:math' show max;

import '../../data/db/database.dart';

const journalFormat = 'journalplan.journal';
const journalFormatVersion = 1;

/// One decoded journal file.
class JournalFile {
  JournalFile({
    required this.id,
    required this.date,
    required this.updatedAt,
    required this.deviceId,
    required this.body,
    this.deletedAt,
    this.conflictOf,
    this.audio = const [],
    this.version = journalFormatVersion,
    Map<String, String>? unknown,
  }) : unknown = unknown ?? const {};

  /// From a `journal_entries` row. [audio] lists the clip paths linked to
  /// the entry (none until M1.7); [unknown] carries front matter read from
  /// the Drive copy that this build doesn't understand.
  factory JournalFile.fromRow(
    JournalEntry row, {
    List<String> audio = const [],
    Map<String, String>? unknown,
  }) => JournalFile(
    id: row.id,
    date: row.date,
    updatedAt: row.updatedAt,
    deviceId: row.deviceId,
    body: row.bodyMarkdown,
    deletedAt: row.deletedAt,
    conflictOf: row.conflictOf,
    audio: audio,
    unknown: unknown,
  );

  final String id;

  /// `2026-12-03`
  final String date;

  /// HLC stamp of the last edit.
  final String updatedAt;
  final String deviceId;

  /// The Markdown, as typed.
  final String body;
  final DateTime? deletedAt;
  final String? conflictOf;

  /// Drive paths of linked audio clips, e.g. `media/audio/….m4a`.
  final List<String> audio;

  /// The `version` the file was written with.
  final int version;

  /// Unknown front matter: key → the raw text after `key:`, including any
  /// indented lines that followed it. Kept in file order.
  final Map<String, String> unknown;

  bool get isDeleted => deletedAt != null;

  /// The row to store locally.
  JournalEntry toRow() => JournalEntry(
    id: id,
    date: date,
    updatedAt: updatedAt,
    deviceId: deviceId,
    deletedAt: deletedAt,
    bodyMarkdown: body,
    conflictOf: conflictOf,
  );
}

/// Writes [f] as a Markdown file with front matter.
String encodeJournal(JournalFile f) {
  final b = StringBuffer('---\n')
    ..writeln('format: $journalFormat')
    // A newer file keeps its version, so older builds still see it as one.
    ..writeln('version: ${max(f.version, journalFormatVersion)}')
    ..writeln('id: ${jsonEncode(f.id)}')
    ..writeln('date: ${jsonEncode(f.date)}')
    ..writeln('updatedAt: ${jsonEncode(f.updatedAt)}')
    ..writeln('deviceId: ${jsonEncode(f.deviceId)}');
  if (f.deletedAt != null) {
    b.writeln(
      'deletedAt: ${jsonEncode(f.deletedAt!.toUtc().toIso8601String())}',
    );
  }
  if (f.conflictOf != null) {
    b.writeln('conflictOf: ${jsonEncode(f.conflictOf)}');
  }
  b.writeln('audio: ${jsonEncode(f.audio)}');
  f.unknown.forEach((k, raw) => b.writeln('$k:$raw'));
  b
    ..writeln('---')
    ..write(f.body);
  return b.toString();
}

/// Reads a journal file. Throws [FormatException] if the front matter is
/// missing, malformed, of another format, or lacks a required key.
JournalFile decodeJournal(String text) {
  // A byte-order mark from a hand edit is not part of the format.
  if (text.startsWith('﻿')) text = text.substring(1);

  final open = RegExp(r'^---[ \t]*\r?\n').matchAsPrefix(text);
  if (open == null) {
    throw const FormatException('Journal file has no front matter');
  }
  final close = RegExp(
    r'^(?:---|\.\.\.)[ \t]*(?:\r?\n|$)',
    multiLine: true,
  ).firstMatch(text.substring(open.end));
  if (close == null) {
    throw const FormatException('Journal front matter is not closed');
  }
  final front = text.substring(open.end, open.end + close.start);
  final body = text.substring(open.end + close.end);

  final fields = _readFrontMatter(front);

  String? str(String key) {
    final raw = fields.remove(key);
    if (raw == null) return null;
    final v = _scalar(raw);
    if (v == null) return null;
    if (v is! String) throw FormatException('Journal $key is not text', raw);
    return v;
  }

  String need(String key) =>
      str(key) ?? (throw FormatException('Journal file has no $key'));

  final format = str('format');
  if (format != null && format != journalFormat) {
    throw FormatException('Not a journal file: $format');
  }
  final versionRaw = fields.remove('version');
  final version = versionRaw == null
      ? journalFormatVersion
      : int.tryParse(versionRaw.trim()) ??
            (throw FormatException('Bad journal version', versionRaw));

  final id = need('id');
  final date = need('date');
  final updatedAt = need('updatedAt');
  final deviceId = need('deviceId');
  final deletedRaw = str('deletedAt');
  final deletedAt = deletedRaw == null
      ? null
      // Local time, as the database hands DateTimes back.
      : DateTime.tryParse(deletedRaw)?.toLocal() ??
            (throw FormatException('Bad deletedAt', deletedRaw));
  final conflictOf = str('conflictOf');

  final audioRaw = fields.remove('audio');
  final audioValue = audioRaw == null ? null : _scalar(audioRaw);
  final List<String> audio;
  if (audioValue == null) {
    audio = const [];
  } else if (audioValue is List && audioValue.every((e) => e is String)) {
    audio = List<String>.unmodifiable(audioValue.cast<String>());
  } else {
    throw FormatException('Journal audio is not a list of paths', audioRaw);
  }

  return JournalFile(
    id: id,
    date: date,
    updatedAt: updatedAt,
    deviceId: deviceId,
    body: body,
    deletedAt: deletedAt,
    conflictOf: conflictOf,
    audio: audio,
    version: version,
    unknown: Map.unmodifiable(fields),
  );
}

final _keyLine = RegExp(r'^([A-Za-z_][\w.-]*):(.*)$');

/// Top-level keys → raw text after the colon. Indented, list and comment
/// lines belong to the key above them; anything before the first key is
/// dropped (comments only).
Map<String, String> _readFrontMatter(String front) {
  final fields = <String, String>{};
  String? current;
  for (final line in const LineSplitter().convert(front)) {
    final m = _keyLine.firstMatch(line);
    if (m != null) {
      current = m.group(1)!;
      if (fields.containsKey(current)) {
        throw FormatException('Duplicate key in journal front matter', current);
      }
      fields[current] = m.group(2)!;
    } else if (current != null) {
      fields[current] = '${fields[current]}\n$line';
    } else if (line.trim().isNotEmpty && !line.trimLeft().startsWith('#')) {
      throw FormatException('Unexpected front matter line', line);
    }
  }
  return fields;
}

/// The value of one known key: a string, a list of strings or null.
Object? _scalar(String raw) {
  final lines = raw.split('\n');
  final first = lines.first.trim();
  final rest = lines.skip(1).where((l) {
    final t = l.trim();
    return t.isNotEmpty && !t.startsWith('#');
  }).toList();

  if (first.isEmpty || first.startsWith('#')) {
    if (rest.isEmpty) return null;
    // A block list: `  - "a"` lines.
    return [
      for (final l in rest)
        if (l.trimLeft().startsWith('- '))
          _scalar(l.trimLeft().substring(2))
        else
          throw FormatException('Unexpected line in a list', l),
    ];
  }
  if (rest.isNotEmpty) {
    throw FormatException('Multi-line values are not supported here', raw);
  }
  if (first == 'null' || first == '~') return null;
  if (first.startsWith('"') || first.startsWith('[')) {
    try {
      return jsonDecode(first);
    } on FormatException {
      throw FormatException('Bad quoted value', first);
    }
  }
  if (first.startsWith("'")) {
    if (first.length < 2 || !first.endsWith("'")) {
      throw FormatException('Bad quoted value', first);
    }
    return first.substring(1, first.length - 1).replaceAll("''", "'");
  }
  // A plain scalar; drop a trailing ` # comment`.
  final hash = first.indexOf(' #');
  return (hash < 0 ? first : first.substring(0, hash)).trim();
}
