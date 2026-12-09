import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/hlc.dart';
import '../../sync/paths.dart';
import '../db/database.dart';
import '../db/outbox.dart';

/// Journal entries: the only code that writes `journal_entries`.
///
/// - One entry per day. Its id is derived from the date (UUID v5), so the
///   phone and the Mac writing on the same day edit the same item.
/// - When two devices both changed the entry between syncs, both versions
///   are kept: the newer one stays the entry, the other becomes a
///   *conflict copy* (its own row and file, `conflictOf` set to the entry's
///   id) until it is resolved in the merge view.
/// - The body is Markdown, stored exactly as typed.
/// - No row exists until something is written. Clearing the text tombstones
///   the entry (so the deletion syncs); writing again brings it back.
/// - Every change queues the entry's file (`YYYY/journal/<date>.md`, or the
///   copy's `<date>.conflict-<id>.md`) in the outbox.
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

  /// The id of the conflict copy that keeps [entryId]'s version [stamp].
  /// Derived, so two devices that spot the same conflict make one copy.
  static String copyId(String entryId, String stamp) =>
      _uuid.v5(_namespace, 'conflict/$entryId/$stamp');

  /// [date]'s entry, or null when nothing is written (none yet, or cleared).
  Stream<JournalEntry?> watchEntry(String date) =>
      _entry(date)
          .watchSingleOrNull()
          .map((e) => e == null || e.deletedAt != null ? null : e);

  /// [date]'s entry row, tombstoned or not; null before anything is written.
  Stream<JournalEntry?> watchEntryRow(String date) =>
      _entry(date).watchSingleOrNull();

  Future<JournalEntry?> entryRow(String date) => _entry(date).getSingleOrNull();

  /// [date]'s text; empty when nothing is written.
  Future<String> body(String date) async {
    final e = await _entry(date).getSingleOrNull();
    return e == null || e.deletedAt != null ? '' : e.bodyMarkdown;
  }

  /// Unresolved conflict copies of [date]'s entry, oldest first.
  Stream<List<JournalEntry>> watchConflicts(String date) =>
      (_db.select(_db.journalEntries)
            ..where(
              (e) => e.conflictOf.equals(entryId(date)) & e.deletedAt.isNull(),
            )
            ..orderBy([(e) => OrderingTerm(expression: e.updatedAt)]))
          .watch();

  /// Saves [body] as [date]'s entry and returns the entry's stamp after
  /// the save (null if there is still no entry). Writes nothing if the text
  /// is unchanged; blank text (only spaces and line breaks) clears the
  /// entry.
  ///
  /// [basedOn] is the stamp of the version the editor started from. If sync
  /// replaced that version in the meantime, the replacement is kept as a
  /// conflict copy instead of being overwritten unseen.
  Future<String?> save(String date, String body, {String? basedOn}) =>
      _db.transaction(() async {
        final row = await _entry(date).getSingleOrNull();
        final blank = body.trim().isEmpty;
        final live = row != null && row.deletedAt == null;

        if (row != null &&
            basedOn != null &&
            row.updatedAt != basedOn &&
            live &&
            row.bodyMarkdown != body) {
          await keepJournalCopy(_db, row, now: _now());
        }

        if (blank) {
          if (!live) return row?.updatedAt;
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
          if (live && row.bodyMarkdown == body) return row.updatedAt;
          await _write(
            row.id,
            JournalEntriesCompanion(
              bodyMarkdown: Value(body),
              deletedAt: const Value(null),
            ),
          );
        }
        await enqueueFiles(_db, [journalFilePath(date)], _now());
        return (await _entry(date).getSingle()).updatedAt;
      });

  /// Settles a conflict from the merge view: [body] becomes [date]'s entry
  /// and the copy [copyId] is tombstoned (its file stays in Drive, empty).
  Future<void> resolveConflict(
    String date, {
    required String copyId,
    required String body,
  }) => _db.transaction(() async {
    await save(date, body);
    final copy = await (_db.select(
      _db.journalEntries,
    )..where((e) => e.id.equals(copyId))).getSingleOrNull();
    if (copy == null || copy.deletedAt != null) return;
    await _write(
      copy.id,
      JournalEntriesCompanion(
        bodyMarkdown: const Value(''),
        deletedAt: Value(_now()),
      ),
    );
    await enqueueFiles(_db, [journalPathOf(copy)], _now());
  });

  /// The day's own entry; conflict copies have other ids.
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

/// The Drive path of a journal row: the day's entry, or a conflict copy.
String journalPathOf(JournalEntry row) => row.conflictOf == null
    ? journalFilePath(row.date)
    : journalConflictFilePath(row.date, row.id);

/// Keeps [version] of a journal entry as a conflict copy and queues its
/// file. The copy keeps the version's own stamp and device, so the merge
/// view can say where and when it was written. Does nothing if that copy
/// already exists (resolved or not) or the version has no text.
Future<void> keepJournalCopy(
  AppDatabase db,
  JournalEntry version, {
  required DateTime now,
}) async {
  if (version.deletedAt != null || version.bodyMarkdown.trim().isEmpty) return;
  final id = JournalRepository.copyId(version.id, version.updatedAt);
  final copy = JournalEntriesCompanion.insert(
    id: id,
    updatedAt: version.updatedAt,
    deviceId: version.deviceId,
    date: version.date,
    bodyMarkdown: Value(version.bodyMarkdown),
    conflictOf: Value(version.id),
  );
  final existing = await (db.select(
    db.journalEntries,
  )..where((e) => e.id.equals(id))).getSingleOrNull();
  if (existing != null) return;
  await db.into(db.journalEntries).insert(copy);
  await enqueueFiles(db, [journalConflictFilePath(version.date, id)], now);
}
