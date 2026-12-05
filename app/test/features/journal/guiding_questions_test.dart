import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/features/journal/guiding_questions.dart';

void main() {
  test('same question all day, on every device', () {
    expect(
      guidingQuestionFor(DateTime(2026, 12, 3, 0, 1)),
      guidingQuestionFor(DateTime(2026, 12, 3, 23, 59)),
    );
  });

  test('a new question each day, every question in turn', () {
    final start = DateTime(2026, 12, 1);
    final seen = <String>[];
    for (var i = 0; i < guidingQuestions.length; i++) {
      seen.add(guidingQuestionFor(DateTime(2026, 12, 1 + i)));
    }
    expect(seen.toSet(), guidingQuestions.toSet());
    expect(
      guidingQuestionFor(DateTime(2026, 12, 1 + guidingQuestions.length)),
      guidingQuestionFor(start),
    );
  });

  test('DST changes neither repeat nor skip a question', () {
    // Clocks change on 8 Mar and 1 Nov 2026 in New York, 29 Mar and
    // 25 Oct in Europe. Consecutive days must still step by one.
    for (final d in [
      DateTime(2026, 3, 7),
      DateTime(2026, 3, 28),
      DateTime(2026, 10, 24),
      DateTime(2026, 10, 31),
    ]) {
      final i = guidingQuestions.indexOf(guidingQuestionFor(d));
      final next = guidingQuestions.indexOf(
        guidingQuestionFor(DateTime(d.year, d.month, d.day + 1)),
      );
      expect(next, (i + 1) % guidingQuestions.length);
    }
  });
}
