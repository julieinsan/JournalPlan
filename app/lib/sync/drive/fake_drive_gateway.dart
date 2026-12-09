import 'dart:convert';
import 'dart:typed_data';

import 'drive_gateway.dart';

/// In-memory Drive for tests. Behaves like the real gateway as far as the
/// contract tests can tell: revision ids change on every write, trashed
/// files disappear from listings, and the change log records every write.
///
/// [peer] creates a second gateway on the same "Drive", as another device
/// would see it.
class FakeDriveGateway implements DriveGateway {
  FakeDriveGateway({
    this.rootName = 'JournalPlan',
    this.email = 'test@example.com',
  }) : _store = _FakeStore();

  FakeDriveGateway._shared(this._store, this.rootName, this.email);

  final _FakeStore _store;

  @override
  final String rootName;
  final String? email;

  /// Another device signed in to the same account.
  FakeDriveGateway peer() => FakeDriveGateway._shared(_store, rootName, email);

  /// The same account working under another root folder
  /// (`JournalPlan-test/`, as the real-Drive tests do).
  FakeDriveGateway peerWithRoot(String root) =>
      FakeDriveGateway._shared(_store, root, email);

  /// Test helper: the text of the non-trashed file at [path] (relative to
  /// the root), or null.
  String? readText(String path) {
    var parent = _rootId();
    final parts = path.split('/');
    for (var i = 0; i < parts.length; i++) {
      final m = _children(parent).where((f) => f.name == parts[i]).toList();
      if (m.isEmpty) return null;
      if (i == parts.length - 1) {
        final b = m.first.bytes;
        return b == null ? null : utf8.decode(b);
      }
      parent = m.first.id;
    }
    return null;
  }

  /// Test helper: writes [text] at [path] (relative to the root) as another
  /// app or a hand edit would, creating folders and the file as needed.
  Future<void> writeText(String path, String text) async {
    final i = path.lastIndexOf('/');
    final folder = await ensureFolder(i < 0 ? '' : path.substring(0, i));
    final name = path.substring(i + 1);
    final existing = await find(folder, name);
    await upload(
      fileId: existing?.id,
      folderId: folder,
      name: name,
      bytes: Uint8List.fromList(utf8.encode(text)),
    );
  }

  /// Test helper: how many non-trashed files called [name] exist anywhere.
  int countNamed(String name) =>
      _store.files.values.where((f) => !f.trashed && f.name == name).length;

  /// Number of API-like calls made, for tests that check batching.
  int get callCount => _store.calls;

  /// Test hook: the next call of any kind throws [error] once.
  void failNext(Object error) => _store.pendingFailure = error;

  /// Test hook for this device only: called with the operation's name
  /// (`upload`, `download`, `changes`, …) before it runs; a non-null result
  /// is thrown instead of running it, like a dropped connection.
  Object? Function(String op)? faultBefore;

  /// Test hook for this device only: called after an upload or trash has
  /// landed in Drive; a non-null result is thrown, as if the reply was lost
  /// (or the app was killed) before the device could record it.
  Object? Function(String op)? faultAfterWrite;

  /// Test hook for this device only: awaited at the start of every upload,
  /// e.g. to make an edit while the upload is "in flight".
  Future<void> Function()? beforeUpload;

  void _call([String op = '']) {
    _store.calls++;
    final f = _store.pendingFailure;
    if (f != null) {
      _store.pendingFailure = null;
      throw f;
    }
    final g = faultBefore?.call(op);
    if (g != null) throw g;
  }

  void _afterWrite(String op) {
    final f = faultAfterWrite?.call(op);
    if (f != null) throw f;
  }

  @override
  Future<String?> accountEmail() async {
    _call('accountEmail');
    return email;
  }

  @override
  Future<String> ensureFolder(String path) async {
    _call('ensureFolder');
    var parent = _rootId();
    for (final part in path.split('/').where((p) => p.isNotEmpty)) {
      final existing = _children(parent)
          .where((f) => f.isFolder && f.name == part);
      parent = existing.isNotEmpty
          ? existing.first.id
          : _create(part, parent, null).id;
    }
    return parent;
  }

  String _rootId() {
    final roots = _store.files.values.where(
      (f) =>
          !f.trashed && f.parentId == null && f.isFolder && f.name == rootName,
    );
    return roots.isNotEmpty ? roots.first.id : _create(rootName, null, null).id;
  }

  Iterable<_FakeFile> _children(String folderId) =>
      _store.files.values.where((f) => !f.trashed && f.parentId == folderId);

  _FakeFile _create(String name, String? parentId, Uint8List? bytes) {
    final f = _FakeFile(
      id: 'f${++_store.nextId}',
      name: name,
      parentId: parentId,
      isFolder: bytes == null,
    );
    _store.files[f.id] = f;
    if (bytes != null) f.write(bytes, ++_store.nextRev);
    _store.log.add(f.id);
    return f;
  }

  _FakeFile _get(String id) {
    final f = _store.files[id];
    if (f == null || f.trashed) throw DriveNotFoundException(id);
    return f;
  }

  @override
  Future<List<DriveEntry>> list(String folderId) async {
    _call('list');
    _get(folderId);
    return [for (final f in _children(folderId)) f.entry];
  }

  @override
  Future<DriveEntry?> find(String folderId, String name) async {
    _call('find');
    final m = _children(folderId).where((f) => f.name == name && !f.isFolder);
    return m.isEmpty ? null : m.first.entry;
  }

  @override
  Future<DriveDownload> download(String fileId) async {
    _call('download');
    final f = _get(fileId);
    return DriveDownload(f.entry, Uint8List.fromList(f.bytes!));
  }

  @override
  Future<DriveEntry> upload({
    String? fileId,
    required String folderId,
    required String name,
    required Uint8List bytes,
    String mimeType = 'application/json',
  }) async {
    _call('upload');
    await beforeUpload?.call();
    if (fileId == null) {
      _get(folderId);
      final created = _create(name, folderId, bytes).entry;
      _afterWrite('upload');
      return created;
    }
    final f = _get(fileId)..write(bytes, ++_store.nextRev);
    _store.log.add(f.id);
    _afterWrite('upload');
    return f.entry;
  }

  @override
  Future<void> trash(String fileId) async {
    _call('trash');
    _get(fileId).trashed = true;
    _store.log.add(fileId);
    _afterWrite('trash');
  }

  @override
  Future<String> startPageToken() async {
    _call('startPageToken');
    return '${_store.log.length}';
  }

  /// Small pages so tests exercise [ChangesPage.nextPageToken].
  static const pageSize = 3;

  @override
  Future<ChangesPage> changes(String pageToken) async {
    _call('changes');
    final start = int.parse(pageToken);
    final end = (start + pageSize).clamp(0, _store.log.length);
    final out = <DriveChange>[];
    for (final id in _store.log.sublist(start, end)) {
      final f = _store.files[id]!;
      out.add(DriveChange(fileId: id, entry: f.entry, removed: false));
    }
    final more = end < _store.log.length;
    return ChangesPage(
      changes: out,
      nextPageToken: more ? '$end' : null,
      newStartPageToken: more ? null : '$end',
    );
  }
}

class _FakeStore {
  final files = <String, _FakeFile>{};
  final log = <String>[];
  int nextId = 0;
  int nextRev = 0;
  int calls = 0;
  Object? pendingFailure;
}

class _FakeFile {
  _FakeFile({
    required this.id,
    required this.name,
    required this.parentId,
    required this.isFolder,
  });

  final String id;
  final String name;
  final String? parentId;
  final bool isFolder;
  bool trashed = false;
  Uint8List? bytes;
  String? rev;
  DateTime modified = DateTime.now().toUtc();

  void write(Uint8List b, int revision) {
    bytes = Uint8List.fromList(b);
    rev = 'r$revision';
    modified = DateTime.now().toUtc();
  }

  DriveEntry get entry => DriveEntry(
    id: id,
    name: name,
    isFolder: isFolder,
    parentId: parentId,
    headRevisionId: rev,
    md5: bytes == null ? null : '${bytes!.length}-${bytes.hashCode}',
    modifiedTime: modified,
    trashed: trashed,
  );
}
