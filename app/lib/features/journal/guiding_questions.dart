/// The journal's guiding questions: a fixed list for now, one per day in
/// turn. Every device shows the same question on the same day. (The
/// creative prompts of Phase 3 are separate.)
library;

const guidingQuestions = <String>[
  'What are you looking forward to today?',
  'What took most of your energy today?',
  'When did you feel most like yourself today?',
  'What surprised you today?',
  'What made you smile or laugh?',
  'What’s on your mind that you haven’t said out loud?',
  'Who did you think about today, and why?',
  'What did you learn today, however small?',
  'What would make tomorrow a good day?',
  'What are you proud of from this week so far?',
  'Where did you notice something beautiful today?',
  'What’s worrying you, and which part of it can you change?',
  'What do you need more of right now?',
  'What would you tell yourself from a year ago?',
];

/// The question for [date] (its time part is ignored).
String guidingQuestionFor(DateTime date) {
  // Count days in UTC so a DST change can't repeat or skip a question.
  final day =
      DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
  return guidingQuestions[day % guidingQuestions.length];
}
