import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/hlc.dart';
import 'package:journalplan/data/repositories/journal_repository.dart';
import 'package:journalplan/sync/codec/journal_codec.dart';

import '../../support/test_db.dart';

JournalFile _file({
  String body = 'Today I finally fixed the bike.\n',
  DateTime? deletedAt,
  String? conflictOf,
  List<String> audio = const [],
  Map<String, String>? unknown,
}) => JournalFile(
  id: '0193a4c2-7b1e-7c3a-9f00-112233445566',
  date: '2026-12-03',
  updatedAt: '2026-12-03T21:04:11.120Z-0000-mac-1a2b',
  deviceId: 'mac-1a2b',
  body: body,
  deletedAt: deletedAt,
  conflictOf: conflictOf,
  audio: audio,
  unknown: unknown,
);

void expectSame(JournalFile a, JournalFile b) {
  expect(a.id, b.id);
  expect(a.date, b.date);
  expect(a.updatedAt, b.updatedAt);
  expect(a.deviceId, b.deviceId);
  expect(a.body, b.body);
  expect(
    a.deletedAt?.millisecondsSinceEpoch,
    b.deletedAt?.millisecondsSinceEpoch,
  );
  expect(a.conflictOf, b.conflictOf);
  expect(a.audio, b.audio);
  expect(a.unknown, b.unknown);
}

void main() {
  test('writes readable Markdown with front matter', () {
    expect(
      encodeJournal(_file()),
      '---\n'
      'format: journalplan.journal\n'
      'version: 1\n'
      'id: "0193a4c2-7b1e-7c3a-9f00-112233445566"\n'
      'date: "2026-12-03"\n'
      'updatedAt: "2026-12-03T21:04:11.120Z-0000-mac-1a2b"\n'
      'deviceId: "mac-1a2b"\n'
      'audio: []\n'
      '---\n'
      'Today I finally fixed the bike.\n',
    );
  });

  group('round-trip keeps the body byte for byte', () {
    final bodies = {
      'empty': '',
      'no trailing newline': 'One line',
      'Markdown':
          '# Thursday\n\n- **bold** and _italic_\n> quote\n\n```\ncode\n```\n',
      'a --- line inside': 'Above\n---\nBelow\n...\n',
      'front-matter lookalike': '---\nid: "fake"\n---\n',
      'CRLF line endings': 'Windows\r\nline\r\n',
      'trailing spaces and blank lines': 'Two spaces  \n\n\n',
      'emoji and accents': 'Café ☕️ with Ana 💛 — “quotes”',
      'leading newline': '\nStarts blank',
    };
    bodies.forEach((name, body) {
      test(name, () {
        final f = _file(body: body);
        final back = decodeJournal(encodeJournal(f));
        expectSame(back, f);
        expect(encodeJournal(back), encodeJournal(f));
      });
    });
  });

  test('awkward metadata survives quoting', () {
    final f = JournalFile(
      id: 'id: with "quotes" and \\ and # hash',
      date: '2026-12-03',
      updatedAt: "it's",
      deviceId: 'tab\there\nnewline',
      body: 'x',
      audio: const ['media/audio/a b.m4a', 'media/audio/“c”.m4a'],
    );
    expectSame(decodeJournal(encodeJournal(f)), f);
  });

  test('tombstone and conflict copy', () {
    final f = _file(
      body: '',
      deletedAt: DateTime.utc(2026, 12, 3, 22, 15, 0, 120),
      conflictOf: '0193a4c2-0000-7000-8000-000000000000',
    );
    final text = encodeJournal(f);
    expect(text, contains('deletedAt: "2026-12-03T22:15:00.120Z"\n'));
    expect(text, endsWith('---\n'));
    final back = decodeJournal(text);
    expectSame(back, f);
    expect(back.isDeleted, isTrue);
  });

  test('local deletedAt is written in UTC', () {
    final local = DateTime(2026, 12, 3, 22, 15);
    final back = decodeJournal(encodeJournal(_file(deletedAt: local)));
    expect(back.deletedAt!.isAtSameMomentAs(local), isTrue);
  });

  group('unknown fields from a newer format', () {
    const newer =
        '---\n'
        'format: journalplan.journal\n'
        'version: 3\n'
        'id: "abc"\n'
        'weather: "rain"\n'
        'date: "2026-12-03"\n'
        'updatedAt: "s"\n'
        'deviceId: "phone-1"\n'
        'tags:\n'
        '  - "family"\n'
        '  - "bike"\n'
        'audio: ["media/audio/x.m4a"]\n'
        'mood: 4  # duplicated here by a future build\n'
        '---\n'
        'Body\n';

    test('are preserved through decode → encode', () {
      final f = decodeJournal(newer);
      expect(f.version, 3);
      expect(f.audio, ['media/audio/x.m4a']);
      expect(f.unknown.keys, ['weather', 'tags', 'mood']);
      final again = encodeJournal(f);
      expect(again, contains('version: 3\n'));
      expect(again, contains('weather: "rain"\n'));
      expect(again, contains('tags:\n  - "family"\n  - "bike"\n'));
      expect(again, contains('mood: 4  # duplicated here by a future build\n'));
      expectSame(decodeJournal(again), f);
    });
  });

  group('hand-edited files', () {
    test('plain and single-quoted scalars, block lists, comments, CRLF', () {
      const text =
          '﻿---\r\n'
          '# written by hand\r\n'
          'id: abc-123\r\n'
          "date: '2026-12-03'\r\n"
          "updatedAt: 'it''s fine'\r\n"
          'deviceId: mac-1 # my laptop\r\n'
          'audio:\r\n'
          '  - media/audio/one.m4a\r\n'
          "  - 'media/audio/two.m4a'\r\n"
          'conflictOf: ~\r\n'
          '---\r\n'
          'Body\r\n';
      final f = decodeJournal(text);
      expect(f.id, 'abc-123');
      expect(f.date, '2026-12-03');
      expect(f.updatedAt, "it's fine");
      expect(f.deviceId, 'mac-1');
      expect(f.audio, ['media/audio/one.m4a', 'media/audio/two.m4a']);
      expect(f.conflictOf, isNull);
      expect(f.body, 'Body\r\n');
    });

    test('missing format and version read as version 1', () {
      final f = decodeJournal(
        '---\nid: a\ndate: d\nupdatedAt: u\ndeviceId: v\n---\n',
      );
      expect(f.version, 1);
      expect(f.body, '');
      expect(f.audio, isEmpty);
    });

    test('closing line at end of file without newline', () {
      final f = decodeJournal(
        '---\nid: a\ndate: d\nupdatedAt: u\ndeviceId: v\n---',
      );
      expect(f.body, '');
    });
  });

  group('rejects', () {
    const ok = 'id: a\ndate: d\nupdatedAt: u\ndeviceId: v\n';
    final bad = {
      'no front matter': 'Just text',
      'unclosed front matter': '---\n$ok',
      'missing id': '---\ndate: d\nupdatedAt: u\ndeviceId: v\n---\n',
      'another format': '---\nformat: journalplan.day\n$ok---\n',
      'bad version': '---\nversion: two\n$ok---\n',
      'duplicate key': '---\n${ok}id: b\n---\n',
      'stray line': '---\n  indented first\n$ok---\n',
      'bad deletedAt': '---\n${ok}deletedAt: "yesterday"\n---\n',
      'audio not a list of text': '---\n${ok}audio: [1, 2]\n---\n',
      'id not text':
          '---\nid: ["a"]\ndate: d\nupdatedAt: u\ndeviceId: v\n---\n',
      'broken quotes': '---\nid: "a\ndate: d\nupdatedAt: u\ndeviceId: v\n---\n',
    };
    bad.forEach((name, text) {
      test(name, () {
        expect(() => decodeJournal(text), throwsFormatException);
      });
    });
  });

  test('DB row → file → row round-trip', () async {
    final db = testDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db, Hlc('mac-1a2b'));
    const body = '# Thursday\n\nRode to the lake. 🚲\n\n---\nP.S. buy lights\n';
    await repo.save('2026-12-03', body);
    final row = (await (db.select(db.journalEntries)).getSingle());

    final back = decodeJournal(encodeJournal(JournalFile.fromRow(row)));
    expect(back.toRow(), row);
    expect(back.body, body);

    // A cleared day round-trips as a tombstone with an empty body.
    await repo.save('2026-12-03', '  \n');
    final gone = await db.select(db.journalEntries).getSingle();
    final goneBack = decodeJournal(encodeJournal(JournalFile.fromRow(gone)));
    expect(goneBack.isDeleted, isTrue);
    expect(goneBack.toRow(), gone);
  });
}
