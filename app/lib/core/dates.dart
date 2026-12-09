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

/// Monday of the ISO week [isoWeek] (`2026-W49` → 30 Nov 2026). Throws a
/// [FormatException] for anything that isn't `YYYY-Www` with a week that
/// exists in that year.
DateTime mondayOfIsoWeek(String isoWeek) {
  final m = RegExp(r'^(\d{4})-W(\d{2})$').firstMatch(isoWeek);
  if (m == null) throw FormatException('Not an ISO week', isoWeek);
  final year = int.parse(m[1]!);
  final week = int.parse(m[2]!);
  // 4 January is always in week 1.
  final week1 = startOfIsoWeek(DateTime(year, 1, 4));
  final monday = DateTime(week1.year, week1.month, week1.day + (week - 1) * 7);
  if (week < 1 || isoWeekId(monday) != isoWeek) {
    throw FormatException('No such ISO week', isoWeek);
  }
  return monday;
}

/// The ISO week [weeks] weeks after (or, negative, before) [isoWeek].
String addIsoWeeks(String isoWeek, int weeks) {
  final m = mondayOfIsoWeek(isoWeek);
  return isoWeekId(DateTime(m.year, m.month, m.day + 7 * weeks));
}

/// `2026-12-03`: the key used for days in the DB and in Drive file names.
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
