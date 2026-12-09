import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/sync/codec/journal_codec.dart';
import 'package:journalplan/sync/codec/sync_doc.dart';
import 'package:journalplan/sync/merge/merge.dart';

String s(int ms, [String dev = 'mac']) =>
    '2026-12-03T10:00:00.${ms.toString().padLeft(3, '0')}Z-0000-$dev';

Item item(String id, int ms, {String text = 't', String dev = 'mac'}) => {
  'id': id,
  'text': text,
  'updatedAt': s(ms, dev),
  'deviceId': dev,
  'deletedAt': null,
};

JournalFile j(
  int ms,
  String body, {
  String dev = 'mac',
  bool deleted = false,
}) => JournalFile(
  id: 'e',
  date: '2026-12-03',
  updatedAt: s(ms, dev),
  deviceId: dev,
  body: body,
  deletedAt: deleted ? DateTime.utc(2026, 12, 3) : null,
);

void main() {
  group('mergeItem', () {
    test('one side only: keep it', () {
      final a = item('a', 1);
      expect(mergeItem(a, null), a);
      expect(mergeItem(null, a), a);
    });

    test('both sides: the higher stamp wins, whole item', () {
      final older = item('a', 1, text: 'old');
      final newer = item('a', 2, text: 'new');
      expect(mergeItem(older, newer)!['text'], 'new');
      expect(mergeItem(newer, older)!['text'], 'new');
    });

    test('delete vs edit: the higher stamp wins', () {
      final del = {...item('a', 2), 'deletedAt': '2026-12-03T10:00:00.000Z'};
      final edit = item('a', 1, text: 'edited');
      expect(mergeItem(edit, del)!['deletedAt'], isNotNull);
      final laterEdit = item('a', 3, text: 'back');
      expect(mergeItem(laterEdit, del)!['deletedAt'], isNull);
    });

    test('same stamp: the remote copy (same edit)', () {
      final local = item('a', 1);
      final remote = {...item('a', 1), 'extra': 1};
      expect(mergeItem(local, remote), remote);
    });

    test('a winning local edit keeps keys only the remote has', () {
      final local = item('a', 2, text: 'mine');
      final remote = {...item('a', 1), 'priority': 'high'};
      final m = mergeItem(local, remote)!;
      expect(m['text'], 'mine');
      expect(m['priority'], 'high');
    });

    test('device id breaks a same-millisecond tie the same way everywhere', () {
      final a = item('x', 5, dev: 'android', text: 'A');
      final b = item('x', 5, dev: 'mac', text: 'M');
      expect(mergeItem(a, b)!['text'], mergeItem(b, a)!['text']);
    });
  });

  group('mergeCollection', () {
    test('union by id, sorted, bad items dropped', () {
      final m = mergeCollection(
        [item('b', 1), item('a', 2, text: 'new')],
        [
          item('a', 1),
          item('c', 1),
          {'id': 'bad'},
          {'text': 'no id'},
        ],
      );
      expect(m.map((i) => i['id']), ['a', 'b', 'c']);
      expect(m.first['text'], 'new');
    });

    test('order of arguments does not change the result', () {
      final x = [item('a', 3, dev: 'mac'), item('b', 1)];
      final y = [item('a', 3, dev: 'ipad'), item('c', 2)];
      expect(mergeCollection(x, y), mergeCollection(y, x));
    });
  });

  group('mergeDocs', () {
    test('collections, single items and unknown parts', () {
      final local = SyncDoc(
        format: dayFormat,
        header: {'date': '2026-12-03'},
        items: {
          'todos': [item('a', 2)],
          'mood': {'value': 3, 'updatedAt': s(5), 'deviceId': 'mac'},
        },
      );
      final remote = SyncDoc(
        format: dayFormat,
        version: 2,
        header: {'date': '2026-12-03', 'mystery': 1},
        items: {
          'todos': [item('b', 1)],
          'mood': {'value': 4, 'updatedAt': s(4), 'deviceId': 'ipad'},
          'stickers': ['?'],
        },
      );
      final m = mergeDocs(local, remote);
      expect(m.version, 2);
      expect(m.header['mystery'], 1);
      expect(m.collection('todos'), hasLength(2));
      expect(m.single('mood')!['value'], 3);
      expect(m.items['stickers'], ['?']);
    });

    test('sameEdits compares stamps, not formatting', () {
      final a = SyncDoc(
        format: dayFormat,
        items: {
          'todos': [item('a', 1)],
        },
      );
      final b = SyncDoc(
        format: dayFormat,
        items: {
          'todos': [
            {...item('a', 1), 'text': 'reformatted'},
          ],
        },
      );
      expect(sameEdits(a, b), isTrue);
      final c = SyncDoc(
        format: dayFormat,
        items: {
          'todos': [item('a', 2)],
        },
      );
      expect(sameEdits(a, c), isFalse);
      expect(sameEdits(a, SyncDoc(format: dayFormat)), isFalse);
    });
  });

  group('mergeJournal', () {
    test('only remote, or same stamp: remote, no copy', () {
      final r = j(1, 'R');
      expect(mergeJournal(local: null, remote: r, baseStamp: null).winner, r);
      final m = mergeJournal(local: j(1, 'R'), remote: r, baseStamp: null);
      expect(m.keepAsCopy, isNull);
    });

    test('local unchanged since the base: remote wins, no copy', () {
      final m = mergeJournal(
        local: j(1, 'base'),
        remote: j(2, 'theirs', dev: 'ipad'),
        baseStamp: s(1),
      );
      expect(m.winner.body, 'theirs');
      expect(m.keepAsCopy, isNull);
    });

    test('remote unchanged since the base: local wins, no copy', () {
      final m = mergeJournal(
        local: j(2, 'mine'),
        remote: j(1, 'base'),
        baseStamp: s(1),
      );
      expect(m.winner.body, 'mine');
      expect(m.keepAsCopy, isNull);
    });

    test('both changed: newer wins, the other is kept as a copy', () {
      final m = mergeJournal(
        local: j(3, 'mine'),
        remote: j(2, 'theirs', dev: 'ipad'),
        baseStamp: s(1),
      );
      expect(m.winner.body, 'mine');
      expect(m.keepAsCopy!.body, 'theirs');
    });

    test('both changed to the same text: no copy', () {
      final m = mergeJournal(
        local: j(3, 'same'),
        remote: j(2, 'same', dev: 'ipad'),
        baseStamp: null,
      );
      expect(m.keepAsCopy, isNull);
    });

    test('a newer clear keeps the other side\'s text as a copy', () {
      final m = mergeJournal(
        local: j(3, '', deleted: true),
        remote: j(2, 'words', dev: 'ipad'),
        baseStamp: s(1),
      );
      expect(m.winner.isDeleted, isTrue);
      expect(m.keepAsCopy!.body, 'words');
    });

    test('an older clear needs no copy', () {
      final m = mergeJournal(
        local: j(2, '', deleted: true),
        remote: j(3, 'words', dev: 'ipad'),
        baseStamp: s(1),
      );
      expect(m.winner.body, 'words');
      expect(m.keepAsCopy, isNull);
    });

    test('a winning local edit keeps unknown front matter', () {
      final remote = JournalFile(
        id: 'e',
        date: '2026-12-03',
        updatedAt: s(1, 'ipad'),
        deviceId: 'ipad',
        body: 'x',
        unknown: const {'mood': ' 4'},
      );
      final m = mergeJournal(
        local: j(2, 'mine'),
        remote: remote,
        baseStamp: s(1, 'ipad'),
      );
      expect(m.winner.unknown, {'mood': ' 4'});
    });
  });
}
