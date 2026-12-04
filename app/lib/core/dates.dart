/// Calendar helpers. All dates are local calendar days with no time part.
library;

/// Strips the time part.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Monday of the ISO week containing [d].
DateTime startOfIsoWeek(DateTime d) {
  final day = dateOnly(d);
  return DateTime(
    day.year,
    day.month,
    day.day - (day.weekday - DateTime.monday),
  );
}

/// The seven days (Mon–Sun) of the ISO week containing [d].
List<DateTime> isoWeekDays(DateTime d) {
  final monday = startOfIsoWeek(d);
  return List.generate(
    7,
    (i) => DateTime(monday.year, monday.month, monday.day + i),
  );
}

/// ISO-8601 week id, e.g. `2026-W49`. Handles week 53 and weeks that
/// belong to the neighbouring year.
String isoWeekId(DateTime d) {
  final day = dateOnly(d);
  // The Thursday of this week decides the ISO year.
  final thursday = DateTime(
    day.year,
    day.month,
    day.day + (DateTime.thursday - day.weekday),
  );
  final jan1 = DateTime(thursday.year, 1, 1);
  final week = 1 + (thursday.difference(jan1).inHours / 24).round() ~/ 7;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

/// `2026-12-03`: the key used for days in the DB and in Drive file names.
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
