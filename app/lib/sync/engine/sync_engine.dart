/// The sync engine (BUILD-PLAN §2.3): mirrors the local database to the
/// `JournalPlan/` folder in Drive and back.
///
/// **Pull.** Drive's change log (`changes.list`) names the files that
/// changed since the stored page token. Each one the app writes is
/// downloaded, merged item by item into the database, and remembered with
/// its revision in `drive_files`. The very first pull on a device has no
/// token, so it walks the whole folder instead.
///
/// **Push.** For each file in the outbox: download Drive's copy, merge it
/// in if it changed since this device last saw it, then upload the merged
/// file and record the new revision. Drive has no conditional write, so two
/// devices can still upload over each other in the moment between; the
/// next pull on the overwritten device sees that Drive lacks some of its
/// edits and queues the file again. Every item survives because merges
/// are per item and nothing is ever removed, only tombstoned.
///
/// **Crash safety.** An outbox row is removed only after its upload is
/// recorded, and only if nobody re-queued the file meanwhile
/// (`outbox.version`). If the app dies between upload and record, the next
/// push finds Drive already has the content and just records it.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/hlc.dart';
import '../../data/db/database.dart';
import '../../data/db/outbox.dart';
import '../../data/repositories/journal_repository.dart';
import '../codec/journal_codec.dart';
import '../codec/sync_doc.dart';
import '../drive/drive_gateway.dart';
import '../merge/merge.dart';
import '../paths.dart';
import 'local_files.dart';

/// Keys in the `sync_state` table.
abstract final class SyncStateKeys {
  /// Drive change-log page token; absent until the first full pull.
  static const changesToken = 'changesToken';

  /// ISO time of the last sync that finished without errors.
  static const lastSyncAt = 'lastSyncAt';
}

/// A file that couldn't be read or written, shown in the sync details.
class SyncProblem {
  const SyncProblem(this.path, this.message);
  final String path;
  final String message;
  @override
  String toString() => '$path: $message';
}

class SyncReport {
  int downloaded = 0;
  int uploaded = 0;
  final problems = <SyncProblem>[];

  @override
  String toString() =>
      'SyncReport(down $downloaded, up $uploaded, problems $problems)';
}

class SyncEngine {
  SyncEngine({
    required AppDatabase db,
    required this._drive,
    required this._hlc,
    DateTime Function()? now,
  }) : _db = db,
       _now = now ?? DateTime.now,
       _files = LocalFiles(db);

  final AppDatabase _db;
  final DriveGateway _drive;
  final Hlc _hlc;
  final DateTime Function() _now;
  final LocalFiles _files;

  /// Pull, then push. Throws on errors that stop the whole sync (network,
  /// sign-in); problems with single files are in the report.
  Future<SyncReport> sync() async {
    final report = SyncReport();
    await pull(report);
    await push(report);
    await _setState(SyncStateKeys.lastSyncAt, _now().toUtc().toIso8601String());
    return report;
  }

  // ---------- pull ----------

  Future<SyncReport> pull([SyncReport? into]) async {
    final report = into ?? SyncReport();
    var token = await _state(SyncStateKeys.changesToken);
    if (token == null) {
      // Take the token first: whatever changes during the walk is then
      // seen again by the next pull, never missed.
      final start = await _drive.startPageToken();
      await _walk(report);
      await _setState(SyncStateKeys.changesToken, start);
      return report;
    }
    while (true) {
      final page = await _drive.changes(token!);
      for (final c in page.changes) {
        final e = c.entry;
        if (c.removed || e == null || e.isFolder || e.trashed) continue;
        await _pullFile(e, report);
      }
      // Saved page by page: a pull cut short resumes where it stopped, and
      // a page seen twice does no harm.
      token = page.nextPageToken ?? page.newStartPageToken;
      if (token != null) await _setState(SyncStateKeys.changesToken, token);
      if (page.nextPageToken == null) break;
    }
    return report;
  }

  /// Forgets the change-log position, so the next pull re-reads every file
  /// ("Check everything again" in the sync details).
  Future<void> resetPull() => (_db.delete(
    _db.syncState,
  )..where((s) => s.key.equals(SyncStateKeys.changesToken))).go();

  /// Every file in the app folder, for the first pull.
  Future<void> _walk(SyncReport report) async {
    final root = await _drive.ensureFolder('');
    for (final e in await _drive.list(root)) {
      if (!e.isFolder) {
        await _pullFile(e, report);
      } else if (RegExp(r'^\d{4}$').hasMatch(e.name)) {
        for (final sub in await _drive.list(e.id)) {
          if (!sub.isFolder) continue;
          if (!const {'days', 'weeks', 'journal'}.contains(sub.name)) continue;
          for (final f in await _drive.list(sub.id)) {
            if (!f.isFolder) await _pullFile(f, report);
          }
        }
      }
    }
  }

  /// Downloads and merges one changed file, if it is one of ours and not
  /// the revision this device already has.
  Future<void> _pullFile(DriveEntry e, SyncReport report) async {
    final known = await (_db.select(
      _db.driveFiles,
    )..where((f) => f.driveFileId.equals(e.id))).getSingleOrNull();
    final SyncPath? p;
    if (known != null) {
      if (known.headRevisionId == e.headRevisionId) return;
      p = SyncPath.parse(known.path);
    } else {
      p = SyncPath.fromName(e.name);
      // Same name, other folder (`JournalPlan-test/`, a copy): not ours.
      if (p == null || e.parentId != await _drive.ensureFolder(p.folder)) {
        return;
      }
    }
    if (p == null) return;
    final DriveDownload dl;
    try {
      dl = await _drive.download(e.id);
    } on DriveNotFoundException {
      return; // trashed or gone since the change was logged
    }
    await _apply(p, dl, report, queueIfBehind: true);
  }

  // ---------- push ----------

  Future<SyncReport> push([SyncReport? into]) async {
    final report = into ?? SyncReport();
    final queued = await (_db.select(
      _db.outbox,
    )..orderBy([(o) => OrderingTerm(expression: o.id)])).get();
    Object? firstError;
    StackTrace? firstStack;
    for (final row in queued) {
      final p = SyncPath.parse(row.filePath);
      if (p == null) {
        report.problems.add(SyncProblem(row.filePath, 'Not a sync path'));
        await _dequeue(row.filePath, row.version);
        continue;
      }
      try {
        await _pushFile(p, report);
      } on DriveAuthException {
        rethrow;
      } on Object catch (e, s) {
        await (_db.update(
          _db.outbox,
        )..where((o) => o.filePath.equals(row.filePath))).write(
          OutboxCompanion(
            attempts: Value(row.attempts + 1),
            lastError: Value('$e'),
          ),
        );
        firstError ??= e;
        firstStack ??= s;
      }
    }
    if (firstError != null) Error.throwWithStackTrace(firstError, firstStack!);
    return report;
  }

  Future<void> _pushFile(SyncPath p, SyncReport report) async {
    final folder = await _drive.ensureFolder(p.folder);
    var known = await _known(p.path);
    var fileId = known?.driveFileId;
    fileId ??= (await _drive.find(folder, p.name))?.id;

    String? remoteText;
    DriveEntry? remoteEntry;
    if (fileId != null) {
      try {
        final dl = await _drive.download(fileId);
        remoteEntry = dl.entry;
        remoteText = utf8.decode(dl.bytes, allowMalformed: true);
        if (known?.driveFileId != fileId ||
            known?.headRevisionId != dl.entry.headRevisionId) {
          await _apply(p, dl, report, queueIfBehind: false);
          known = await _known(p.path);
        }
      } on DriveNotFoundException {
        // Trashed in Drive by hand: write a new file.
        fileId = null;
        remoteText = null;
        remoteEntry = null;
      }
    }

    // Read the outbox version and the content together, so an edit landing
    // after this point keeps the file queued.
    final (version, text) = await _db.transaction(() async {
      final row = await (_db.select(
        _db.outbox,
      )..where((o) => o.filePath.equals(p.path))).getSingleOrNull();
      final text = await _render(p, known?.content);
      return (row?.version, text);
    });
    if (text == null) {
      // Nothing local behind the path (a copy resolved away, say).
      if (version != null) await _dequeue(p.path, version);
      return;
    }

    if (text != remoteText) {
      final entry = await _drive.upload(
        fileId: fileId,
        folderId: folder,
        name: p.name,
        bytes: Uint8List.fromList(utf8.encode(text)),
        mimeType: p.path.endsWith('.md') ? 'text/markdown' : 'application/json',
      );
      report.uploaded++;
      await _remember(p.path, entry, text);
    } else if (remoteEntry != null && known?.content != text) {
      // Drive already had it (an upload whose record was lost).
      await _remember(p.path, remoteEntry, text);
    }
    if (version != null) await _dequeue(p.path, version);
  }

  /// The text to upload for [p], or null if there is nothing local.
  Future<String?> _render(SyncPath p, String? baseText) async {
    if (p.kind == SyncFileKind.journal ||
        p.kind == SyncFileKind.journalConflict) {
      final row = await _files.journalRow(p);
      if (row == null) return null;
      final base = _tryJournal(baseText);
      return encodeJournal(
        JournalFile.fromRow(
          row,
          audio: base?.audio ?? const [],
          unknown: base?.unknown,
        ),
      );
    }
    final base = baseText == null ? null : _tryDoc(p, baseText);
    return encodeSyncDoc(await _files.forUpload(p, base));
  }

  // ---------- merge into the database ----------

  /// Merges a downloaded file into the database and records its revision.
  /// With [queueIfBehind], a file that lacks some local edits is queued
  /// for upload.
  Future<void> _apply(
    SyncPath p,
    DriveDownload dl,
    SyncReport report, {
    required bool queueIfBehind,
  }) async {
    final text = utf8.decode(dl.bytes, allowMalformed: true);
    try {
      await _db.transaction(() async {
        final known = await _known(p.path);
        // A second Drive file with the same name (two devices created it at
        // once): merge its content, but keep using the file we know.
        final foreign = known != null && known.driveFileId != dl.entry.id;
        final bool behind;
        if (p.kind == SyncFileKind.journal ||
            p.kind == SyncFileKind.journalConflict) {
          behind = await _applyJournal(p, text, known?.content);
        } else {
          final remote = _decodeDoc(p, text);
          _observe(stampIndex(remote).values);
          final merged = mergeDocs(await _files.read(p), remote);
          await _files.write(p, merged);
          final out = await _files.forUpload(p, remote);
          behind = !sameEdits(out, remote);
        }
        if (!foreign) await _remember(p.path, dl.entry, text);
        if ((behind || foreign) && queueIfBehind) {
          await enqueueFiles(_db, [p.path], _now());
        }
      });
      report.downloaded++;
    } on FormatException catch (e) {
      report.problems.add(SyncProblem(p.path, e.message));
    }
  }

  /// Returns true if Drive's copy lacks the local version.
  Future<bool> _applyJournal(SyncPath p, String text, String? baseText) async {
    final remote = decodeJournal(text);
    _observe([remote.updatedAt]);
    final row = await _files.journalRow(p);
    final local = row == null ? null : JournalFile.fromRow(row);
    if (p.kind == SyncFileKind.journal &&
        remote.id != JournalRepository.entryId(p.key)) {
      throw const FormatException('Journal id does not match its date');
    }
    if (p.kind == SyncFileKind.journalConflict) {
      if (remote.conflictOf == null) {
        throw const FormatException('Conflict copy has no conflictOf');
      }
      // Copies merge like any item: newer wins.
      if (local == null || remote.updatedAt.compareTo(local.updatedAt) > 0) {
        await _files.writeJournal(remote);
        return false;
      }
      return local.updatedAt != remote.updatedAt;
    }
    final m = mergeJournal(
      local: local,
      remote: remote,
      baseStamp: _tryJournal(baseText)?.updatedAt,
    );
    if (m.winner.updatedAt != local?.updatedAt) {
      await _files.writeJournal(m.winner);
    }
    if (m.keepAsCopy case final loser?) {
      await keepJournalCopy(_db, loser.toRow(), now: _now());
    }
    return m.winner.updatedAt != remote.updatedAt;
  }

  // ---------- bookkeeping ----------

  Future<DriveFile?> _known(String path) => (_db.select(
    _db.driveFiles,
  )..where((f) => f.path.equals(path))).getSingleOrNull();

  Future<void> _remember(String path, DriveEntry e, String content) => _db
      .into(_db.driveFiles)
      .insertOnConflictUpdate(
        DriveFilesCompanion.insert(
          path: path,
          driveFileId: e.id,
          headRevisionId: Value(e.headRevisionId),
          md5: Value(e.md5),
          lastSyncedAt: Value(_now()),
          content: Value(content),
        ),
      );

  Future<void> _dequeue(String path, int version) => (_db.delete(
    _db.outbox,
  )..where((o) => o.filePath.equals(path) & o.version.equals(version))).go();

  void _observe(Iterable<String> stamps) {
    for (final s in stamps) {
      _hlc.observe(s);
    }
  }

  Future<String?> _state(String key) async => (await (_db.select(
    _db.syncState,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _setState(String key, String value) => _db
      .into(_db.syncState)
      .insertOnConflictUpdate(
        SyncStateCompanion.insert(key: key, value: value),
      );

  static SyncDoc _decodeDoc(SyncPath p, String text) => decodeSyncDoc(
    text,
    format: switch (p.kind) {
      SyncFileKind.settings => settingsFormat,
      SyncFileKind.day => dayFormat,
      SyncFileKind.week => weekFormat,
      _ => throw ArgumentError(p),
    },
  );

  static SyncDoc? _tryDoc(SyncPath p, String text) {
    try {
      return _decodeDoc(p, text);
    } on FormatException {
      return null;
    }
  }

  static JournalFile? _tryJournal(String? text) {
    if (text == null) return null;
    try {
      return decodeJournal(text);
    } on FormatException {
      return null;
    }
  }
}
