import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/hlc.dart';
import '../../sync/paths.dart';
import '../db/database.dart';

/// Journal entries: the only code that writes `journal_entries`.
///
/// - One entry per day. Its id is derived from the date (UUID v5), so the
///   phone and the Mac writing on the same day edit the same item; when
///   both changed it between syncs, M1.6 keeps both versions (the loser as
///   a conflict copy with `conflictOf` set).
/// - The body is Markdown, stored exactly as typed.
/// - No row exists until something is written. Clearing the text tombstones
///   the entry (so the deletion syncs); writing again brings it back.
/// - Every change queues `YYYY/journal/<date>.md` in the outbox.
class JournalRepository {
  JournalRepository(this._db, this._hlc, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final Hlc _hlc;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  /// Namespace for journal entry ids (a fixed random UUID).
  static const _namespace = '45383649-566a-4403-b10f-fb13ddff5bb3';

  /// The id of [date]'s entry.
  static String entryId(String date) => _uuid.v5(_namespace, 'journal/$date');

  /// [date]'s entry, or null when nothing is written (none yet, or cleared).
  Stream<JournalEntry?> watchEntry(String date) =>
      _entry(date)
          .watchSingleOrNull()
          .map((e) => e == null || e.deletedAt != null ? null : e);

  /// [date]'s text; empty when nothing is written.
  Future<String> body(String date) async {
    final e = await _entry(date).getSingleOrNull();
    return e == null || e.deletedAt != null ? '' : e.bodyMarkdown;
  }

  /// Saves [body] as [date]'s entry. Writes nothing if the text is
  /// unchanged; blank text (only spaces and line breaks) clears the entry.
  Future<void> save(String date, String body) => _db.transaction(() async {
    final row = await _entry(date).getSingleOrNull();
    final blank = body.trim().isEmpty;
    final live = row != null && row.deletedAt == null;

    if (blank) {
      if (!live) return;
      await _write(
        row.id,
        JournalEntriesCompanion(
          bodyMarkdown: const Value(''),
          deletedAt: Value(_now()),
        ),
      );
    } else if (row == null) {
      await _db
          .into(_db.journalEntries)
          .insert(
            JournalEntriesCompanion.insert(
              id: entryId(date),
              updatedAt: _hlc.next(),
              deviceId: _hlc.deviceId,
              date: date,
              bodyMarkdown: Value(body),
            ),
          );
    } else {
      if (live && row.bodyMarkdown == body) return;
      await _write(
        row.id,
        JournalEntriesCompanion(
          bodyMarkdown: Value(body),
          deletedAt: const Value(null),
        ),
      );
    }
    await _db
        .into(_db.outbox)
        .insert(
          OutboxCompanion.insert(
            filePath: journalFilePath(date),
            enqueuedAt: _now(),
          ),
          mode: InsertMode.insertOrIgnore,
        );
  });

  /// The day's own entry; conflict copies (M1.6) have other ids.
  SimpleSelectStatement<$JournalEntriesTable, JournalEntry> _entry(
    String date,
  ) => _db.select(_db.journalEntries)..where((e) => e.id.equals(entryId(date)));

  Future<void> _write(String id, JournalEntriesCompanion change) =>
      (_db.update(_db.journalEntries)..where((e) => e.id.equals(id))).write(
        change.copyWith(
          updatedAt: Value(_hlc.next()),
          deviceId: Value(_hlc.deviceId),
        ),
      );
}
