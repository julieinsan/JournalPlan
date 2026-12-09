import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/sync/codec/sync_doc.dart';
import 'package:journalplan/sync/paths.dart';

void main() {
  group('SyncDoc codec', () {
    test('round trip keeps everything, unknown keys included', () {
      final doc = SyncDoc(
        format: dayFormat,
        header: {
          'date': '2026-12-03',
          'futureHeader': {'a': 1},
        },
        items: {
          'todos': [
            {
              'id': 'a',
              'text': 'é ✓ "quoted"',
              'updatedAt': 'x',
              'extra': [1],
            },
          ],
          'newThing': 'kept',
        },
      );
      final text = encodeSyncDoc(doc);
      final back = decodeSyncDoc(text, format: dayFormat);
      expect(back.header, doc.header);
      expect(back.items, doc.items);
      expect(encodeSyncDoc(back), text, reason: 'stable bytes');
    });

    test('format, version and header come first, items last', () {
      final text = encodeSyncDoc(
        SyncDoc(format: weekFormat, header: {'isoWeek': '2026-W49'}),
      );
      expect(text.indexOf('"format"'), lessThan(text.indexOf('"isoWeek"')));
      expect(text.indexOf('"isoWeek"'), lessThan(text.indexOf('"items"')));
      expect(text, endsWith('}\n'));
    });

    test('a newer version number is kept', () {
      final back = decodeSyncDoc(
        '{"format":"journalplan.day","version":7,"items":{}}',
        format: dayFormat,
      );
      expect(back.version, 7);
      expect(encodeSyncDoc(back), contains('"version": 7'));
    });

    test('rejects what is not a sync file of that format', () {
      for (final bad in [
        '[]',
        'nope',
        '{"format":"journalplan.week","items":{}}',
        '{"format":"journalplan.day","items":[]}',
      ]) {
        expect(
          () => decodeSyncDoc(bad, format: dayFormat),
          throwsFormatException,
          reason: bad,
        );
      }
    });

    test('a byte-order mark is ignored', () {
      final d = decodeSyncDoc(
        '﻿{"format":"journalplan.settings","version":1,"items":{}}',
        format: settingsFormat,
      );
      expect(d.items, isEmpty);
    });
  });

  group('SyncPath', () {
    test('every path the app writes parses back', () {
      for (final (path, kind, key) in [
        (settingsFilePath, SyncFileKind.settings, ''),
        (dayFilePath('2026-12-03'), SyncFileKind.day, '2026-12-03'),
        (weekFilePath('2027-W01'), SyncFileKind.week, '2027-W01'),
        (journalFilePath('2026-12-03'), SyncFileKind.journal, '2026-12-03'),
        (
          journalConflictFilePath('2026-12-03', '1a2b3c4d-0000-5000-8000-0'),
          SyncFileKind.journalConflict,
          '2026-12-03',
        ),
      ]) {
        final p = SyncPath.parse(path)!;
        expect((p.kind, p.key, p.path), (kind, key, path));
        expect(SyncPath.fromName(p.name), p);
      }
    });

    test('folder and name', () {
      final p = SyncPath.parse('2026/days/2026-12-03.json')!;
      expect(p.folder, '2026/days');
      expect(p.name, '2026-12-03.json');
      expect(SyncPath.parse(settingsFilePath)!.folder, '');
    });

    test('other files are not sync paths', () {
      for (final bad in [
        'devices/mac-1a2b.json',
        '2026/days/notes.json',
        '2025/days/2026-12-03.json',
        '2026/weeks/2026-12-03.json',
        '2026/journal/2026-12-03.json',
        'media/audio/2026-12-03-0814.m4a',
      ]) {
        expect(SyncPath.parse(bad), isNull, reason: bad);
      }
      expect(SyncPath.fromName('mac-1a2b.json'), isNull);
    });
  });
}
