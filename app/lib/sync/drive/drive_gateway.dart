/// The app's only window onto Google Drive (BUILD-PLAN §1.2 rule 4).
///
/// Paths are relative to the app's root folder (`JournalPlan/` in normal
/// use, `JournalPlan-test/` for the real-Drive test run) and use `/`, e.g.
/// `2026/days`. The real implementation talks to the Drive API; the fake in
/// `fake_drive_gateway.dart` keeps everything in memory for tests.
library;

import 'dart:typed_data';

abstract interface class DriveGateway {
  /// Name of the root folder this gateway works under.
  String get rootName;

  /// The signed-in account's email, for the settings screen.
  Future<String?> accountEmail();

  /// Returns the id of the folder at [path] (relative to the root), creating
  /// the root and any missing folders on the way. `''` is the root itself.
  Future<String> ensureFolder(String path);

  /// Non-trashed files and folders directly inside [folderId].
  Future<List<DriveEntry>> list(String folderId);

  /// The non-trashed file called [name] in [folderId], if any.
  Future<DriveEntry?> find(String folderId, String name);

  /// Downloads a file's current content.
  Future<DriveDownload> download(String fileId);

  /// Creates `name` in [folderId] when [fileId] is null, otherwise replaces
  /// the content of [fileId]. Returns the entry after the write.
  Future<DriveEntry> upload({
    String? fileId,
    required String folderId,
    required String name,
    required Uint8List bytes,
    String mimeType = 'application/json',
  });

  /// Moves a file to Drive's trash. The app never hard-deletes (BUILD-PLAN §8).
  Future<void> trash(String fileId);

  /// Token marking "now" in the change log; pass it to [changes] later.
  Future<String> startPageToken();

  /// Everything that changed since [pageToken]. Follow [ChangesPage.nextPageToken]
  /// until it is null, then keep [ChangesPage.newStartPageToken] for next time.
  Future<ChangesPage> changes(String pageToken);
}

class DriveEntry {
  const DriveEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    this.parentId,
    this.headRevisionId,
    this.md5,
    this.modifiedTime,
    this.trashed = false,
  });

  final String id;
  final String name;
  final bool isFolder;
  final String? parentId;

  /// Changes on every content write; the sync engine compares it to decide
  /// whether to re-download before merging.
  final String? headRevisionId;
  final String? md5;
  final DateTime? modifiedTime;
  final bool trashed;

  @override
  String toString() => 'DriveEntry($name, $id, rev $headRevisionId)';
}

class DriveDownload {
  const DriveDownload(this.entry, this.bytes);
  final DriveEntry entry;
  final Uint8List bytes;
}

class DriveChange {
  const DriveChange({required this.fileId, this.entry, required this.removed});
  final String fileId;

  /// Null when [removed] (deleted, or access lost).
  final DriveEntry? entry;
  final bool removed;
}

class ChangesPage {
  const ChangesPage({
    required this.changes,
    this.nextPageToken,
    this.newStartPageToken,
  });

  final List<DriveChange> changes;
  final String? nextPageToken;
  final String? newStartPageToken;
}

/// Thrown when Drive says the stored credentials no longer work, so the UI
/// can show the signed-out screen instead of a generic error.
class DriveAuthException implements Exception {
  const DriveAuthException(this.message);
  final String message;
  @override
  String toString() => 'DriveAuthException: $message';
}

class DriveNotFoundException implements Exception {
  const DriveNotFoundException(this.fileId);
  final String fileId;
  @override
  String toString() => 'DriveNotFoundException: $fileId';
}
