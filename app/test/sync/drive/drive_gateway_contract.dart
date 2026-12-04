import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/sync/drive/drive_gateway.dart';

/// Behaviour every [DriveGateway] must have. Runs against the fake in unit
/// tests and against real Drive (in a `JournalPlan-test/` folder) from
/// `integration_test/drive_contract_test.dart`.
///
/// [makePair] returns two gateways on the same account, like two devices.
/// Each test uses a fresh [scope] folder so runs against real Drive don't
/// see each other's files.
void driveGatewayContract(
  String label,
  Future<(DriveGateway, DriveGateway)> Function() makePair,
) {
  group('DriveGateway contract ($label)', () {
    late DriveGateway a;
    late DriveGateway b;
    late String scope;

    setUp(() async {
      (a, b) = await makePair();
      scope = 'contract-${DateTime.now().microsecondsSinceEpoch}';
    });

    // Leave nothing behind: move this test's folder to Drive's trash.
    tearDown(() async {
      await a.trash(await a.ensureFolder(scope));
    });

    Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

    test('ensureFolder is idempotent and nests', () async {
      final f1 = await a.ensureFolder('$scope/2026/days');
      final f2 = await a.ensureFolder('$scope/2026/days');
      expect(f2, f1);
      final year = await a.ensureFolder('$scope/2026');
      final names = (await a.list(year)).map((e) => e.name);
      expect(names, contains('days'));
    });

    test('a second device finds the same folders, not new ones', () async {
      final fa = await a.ensureFolder('$scope/media');
      final fb = await b.ensureFolder('$scope/media');
      expect(fb, fa);
      expect(await a.ensureFolder(''), await b.ensureFolder(''));
    });

    test('upload creates, download returns the bytes', () async {
      final dir = await a.ensureFolder(scope);
      final e = await a.upload(
        folderId: dir,
        name: 'x.json',
        bytes: bytes('{"v":1}'),
      );
      expect(e.name, 'x.json');
      expect(e.isFolder, isFalse);
      expect(e.headRevisionId, isNotNull);
      final d = await b.download(e.id);
      expect(utf8.decode(d.bytes), '{"v":1}');
    });

    test('update replaces content and changes the revision', () async {
      final dir = await a.ensureFolder(scope);
      final e1 = await a.upload(
        folderId: dir,
        name: 'y.json',
        bytes: bytes('1'),
      );
      final e2 = await b.upload(
        fileId: e1.id,
        folderId: dir,
        name: 'y.json',
        bytes: bytes('2'),
      );
      expect(e2.id, e1.id);
      expect(e2.headRevisionId, isNot(e1.headRevisionId));
      expect(utf8.decode((await a.download(e1.id)).bytes), '2');
    });

    test('find and list see files from the other device', () async {
      final dir = await a.ensureFolder(scope);
      await a.upload(folderId: dir, name: 'from-a.json', bytes: bytes('a'));
      final dirB = await b.ensureFolder(scope);
      expect(await b.find(dirB, 'from-a.json'), isNotNull);
      expect(await b.find(dirB, 'missing.json'), isNull);
      expect((await b.list(dirB)).map((e) => e.name), ['from-a.json']);
    });

    test('trash hides a file from find and list', () async {
      final dir = await a.ensureFolder(scope);
      final e = await a.upload(
        folderId: dir,
        name: 'gone.json',
        bytes: bytes('x'),
      );
      await a.trash(e.id);
      expect(await a.find(dir, 'gone.json'), isNull);
      expect(await a.list(dir), isEmpty);
    });

    test(
      'changes since a start token include the other device\'s write',
      () async {
        final dir = await a.ensureFolder(scope);
        final token = await b.startPageToken();
        final e = await a.upload(
          folderId: dir,
          name: 'c.json',
          bytes: bytes('c'),
        );

        final seen = <String>{};
        String? next = token;
        String? newStart;
        // Real Drive's change log can lag a few seconds behind a write.
        for (var attempt = 0; attempt < 10 && !seen.contains(e.id); attempt++) {
          next = newStart ?? token;
          while (next != null) {
            final page = await b.changes(next);
            seen.addAll(page.changes.map((c) => c.fileId));
            next = page.nextPageToken;
            newStart = page.newStartPageToken ?? newStart;
          }
          if (!seen.contains(e.id)) {
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }
        expect(seen, contains(e.id));
        expect(newStart, isNotNull);
      },
    );

    test('download of an unknown id throws DriveNotFoundException', () async {
      await expectLater(
        a.download('no-such-file-id'),
        throwsA(isA<DriveNotFoundException>()),
      );
    });
  });
}
