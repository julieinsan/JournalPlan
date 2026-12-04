import 'dart:async';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import 'drive_gateway.dart';

/// [DriveGateway] on the Drive v3 API. With the `drive.file` scope it only
/// ever sees files this app (this Cloud project) created.
class GoogleDriveGateway implements DriveGateway {
  GoogleDriveGateway(http.Client client, {this.rootName = 'JournalPlan'})
    : _api = drive.DriveApi(client);

  final drive.DriveApi _api;

  @override
  final String rootName;

  static const _folderMime = 'application/vnd.google-apps.folder';
  static const _fileFields =
      'id,name,mimeType,parents,headRevisionId,md5Checksum,modifiedTime,trashed';

  /// Folder ids by path; folders never move, so this is safe to keep.
  final _folders = <String, String>{};

  @override
  Future<String?> accountEmail() => _guard(() async {
    final about = await _api.about.get($fields: 'user(emailAddress)');
    return about.user?.emailAddress;
  });

  @override
  Future<String> ensureFolder(String path) => _guard(() async {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    var parent = await _ensureChildFolder('root', rootName, '');
    var soFar = '';
    for (final part in parts) {
      soFar = soFar.isEmpty ? part : '$soFar/$part';
      parent = await _ensureChildFolder(parent, part, soFar);
    }
    return parent;
  });

  /// Finds or creates folder [name] in [parentId]. When two devices create
  /// the same folder at once, Drive ends up with two; everyone settles on
  /// the oldest, so they still agree.
  Future<String> _ensureChildFolder(
    String parentId,
    String name,
    String cacheKey,
  ) async {
    final cached = _folders[cacheKey];
    if (cached != null) return cached;

    Future<String?> lookup() async {
      final res = await _api.files.list(
        q:
            "name = '${_escape(name)}' and mimeType = '$_folderMime' "
            "and '$parentId' in parents and trashed = false",
        orderBy: 'createdTime',
        spaces: 'drive',
        pageSize: 10,
        $fields: 'files(id)',
      );
      final files = res.files ?? const [];
      return files.isEmpty ? null : files.first.id;
    }

    var id = await lookup();
    if (id == null) {
      await _api.files.create(
        drive.File(name: name, mimeType: _folderMime, parents: [parentId]),
        $fields: 'id',
      );
      id = await lookup(); // oldest wins if another device raced us
    }
    if (id == null) throw StateError('Drive did not return folder $name');
    return _folders[cacheKey] = id;
  }

  @override
  Future<List<DriveEntry>> list(String folderId) => _guard(() async {
    final out = <DriveEntry>[];
    String? pageToken;
    do {
      final res = await _api.files.list(
        q: "'$folderId' in parents and trashed = false",
        spaces: 'drive',
        pageSize: 1000,
        pageToken: pageToken,
        $fields: 'nextPageToken,files($_fileFields)',
      );
      out.addAll((res.files ?? const []).map(_entry));
      pageToken = res.nextPageToken;
    } while (pageToken != null);
    return out;
  });

  @override
  Future<DriveEntry?> find(String folderId, String name) => _guard(() async {
    final res = await _api.files.list(
      q:
          "name = '${_escape(name)}' and '$folderId' in parents "
          "and mimeType != '$_folderMime' and trashed = false",
      orderBy: 'createdTime',
      spaces: 'drive',
      pageSize: 1,
      $fields: 'files($_fileFields)',
    );
    final files = res.files ?? const [];
    return files.isEmpty ? null : _entry(files.first);
  });

  @override
  Future<DriveDownload> download(String fileId) => _guard(() async {
    final meta =
        await _api.files.get(fileId, $fields: _fileFields) as drive.File;
    if (meta.trashed ?? false) throw DriveNotFoundException(fileId);
    final media = await _api.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    ) as drive.Media;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      builder.add(chunk);
    }
    return DriveDownload(_entry(meta), builder.takeBytes());
  }, notFoundId: fileId);

  @override
  Future<DriveEntry> upload({
    String? fileId,
    required String folderId,
    required String name,
    required Uint8List bytes,
    String mimeType = 'application/json',
  }) => _guard(() async {
    final media = drive.Media(
      Stream.value(bytes),
      bytes.length,
      contentType: mimeType,
    );
    final f = fileId == null
        ? await _api.files.create(
            drive.File(name: name, parents: [folderId], mimeType: mimeType),
            uploadMedia: media,
            $fields: _fileFields,
          )
        : await _api.files.update(
            drive.File(),
            fileId,
            uploadMedia: media,
            $fields: _fileFields,
          );
    return _entry(f);
  }, notFoundId: fileId);

  @override
  Future<void> trash(String fileId) => _guard(() async {
    await _api.files.update(drive.File(trashed: true), fileId, $fields: 'id');
  }, notFoundId: fileId);

  @override
  Future<String> startPageToken() => _guard(() async {
    final t = await _api.changes.getStartPageToken();
    return t.startPageToken!;
  });

  @override
  Future<ChangesPage> changes(String pageToken) => _guard(() async {
    final res = await _api.changes.list(
      pageToken,
      spaces: 'drive',
      includeRemoved: true,
      pageSize: 1000,
      $fields:
          'nextPageToken,newStartPageToken,'
          'changes(fileId,removed,file($_fileFields))',
    );
    return ChangesPage(
      changes: [
        for (final c in res.changes ?? const <drive.Change>[])
          DriveChange(
            fileId: c.fileId!,
            removed: c.removed ?? false,
            entry: c.file == null ? null : _entry(c.file!),
          ),
      ],
      nextPageToken: res.nextPageToken,
      newStartPageToken: res.newStartPageToken,
    );
  });

  DriveEntry _entry(drive.File f) => DriveEntry(
    id: f.id!,
    name: f.name ?? '',
    isFolder: f.mimeType == _folderMime,
    parentId: (f.parents?.isNotEmpty ?? false) ? f.parents!.first : null,
    headRevisionId: f.headRevisionId,
    md5: f.md5Checksum,
    modifiedTime: f.modifiedTime,
    trashed: f.trashed ?? false,
  );

  static String _escape(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  /// Maps API errors to the gateway's exception types.
  Future<T> _guard<T>(Future<T> Function() body, {String? notFoundId}) async {
    try {
      return await body();
    } on drive.DetailedApiRequestError catch (e) {
      if (e.status == 401) {
        throw DriveAuthException(e.message ?? 'unauthorized');
      }
      if (e.status == 404) throw DriveNotFoundException(notFoundId ?? '?');
      // 400 "Invalid Value" is what Drive answers for a malformed file id.
      if (e.status == 400 && notFoundId != null) {
        throw DriveNotFoundException(notFoundId);
      }
      rethrow;
    }
  }
}
