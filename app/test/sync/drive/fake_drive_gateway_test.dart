import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/sync/drive/fake_drive_gateway.dart';

import 'drive_gateway_contract.dart';

void main() {
  driveGatewayContract('fake', () async {
    final a = FakeDriveGateway();
    return (a, a.peer());
  });

  test('changes are paged', () async {
    final g = FakeDriveGateway();
    final token = await g.startPageToken();
    final dir = await g.ensureFolder('p');
    for (var i = 0; i < FakeDriveGateway.pageSize * 2; i++) {
      await g.upload(folderId: dir, name: '$i', bytes: Uint8List(1));
    }
    final first = await g.changes(token);
    expect(first.changes, hasLength(FakeDriveGateway.pageSize));
    expect(first.nextPageToken, isNotNull);
    expect(first.newStartPageToken, isNull);
  });

  test('failNext injects one failure', () async {
    final g = FakeDriveGateway()..failNext(StateError('network'));
    await expectLater(g.ensureFolder('x'), throwsStateError);
    expect(await g.ensureFolder('x'), isNotEmpty);
  });
}
