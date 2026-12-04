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

  /// Number of API-like calls made, for tests that check batching.
  int get callCount => _store.calls;

  /// Test hook: the next call of any kind throws [error] once.
  void failNext(Object error) => _store.pendingFailure = error;

  void _call() {
    _store.calls++;
    final f = _store.pendingFailure;
    if (f != null) {
      _store.pendingFailure = null;
      throw f;
    }
  }

  @override
  Future<String?> accountEmail() async {
    _call();
    return email;
  }

  @override
  Future<String> ensureFolder(String path) async {
    _call();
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
    _call();
    _get(folderId);
    return [for (final f in _children(folderId)) f.entry];
  }

  @override
  Future<DriveEntry?> find(String folderId, String name) async {
    _call();
    final m = _children(folderId).where((f) => f.name == name && !f.isFolder);
    return m.isEmpty ? null : m.first.entry;
  }

  @override
  Future<DriveDownload> download(String fileId) async {
    _call();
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
    _call();
    if (fileId == null) {
      _get(folderId);
      return _create(name, folderId, bytes).entry;
    }
    final f = _get(fileId)..write(bytes, ++_store.nextRev);
    _store.log.add(f.id);
    return f.entry;
  }

  @override
  Future<void> trash(String fileId) async {
    _call();
    _get(fileId).trashed = true;
    _store.log.add(fileId);
  }

  @override
  Future<String> startPageToken() async {
    _call();
    return '${_store.log.length}';
  }

  /// Small pages so tests exercise [ChangesPage.nextPageToken].
  static const pageSize = 3;

  @override
  Future<ChangesPage> changes(String pageToken) async {
    _call();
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
