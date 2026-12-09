import 'package:flutter_test/flutter_test.dart';
import 'package:journalplan/core/dates.dart';

void main() {
  group('isoWeekId', () {
    final cases = {
      DateTime(2026, 12, 3): '2026-W49',
      DateTime(2026, 1, 1): '2026-W01', // Thursday
      DateTime(2027, 1, 1): '2026-W53', // Friday → last week of 2026
      DateTime(2027, 1, 3): '2026-W53', // Sunday
      DateTime(2027, 1, 4): '2027-W01', // Monday
      DateTime(2024, 12, 30): '2025-W01', // Monday belongs to next ISO year
      DateTime(2020, 12, 31): '2020-W53',
    };
    cases.forEach((date, expected) {
      test('${dateKey(date)} → $expected', () {
        expect(isoWeekId(date), expected);
      });
    });
  });

  test('isoWeekDays runs Monday to Sunday, across a month boundary', () {
    final days = isoWeekDays(DateTime(2026, 12, 3));
    expect(days.map(dateKey), [
      '2026-11-30',
      '2026-12-01',
      '2026-12-02',
      '2026-12-03',
      '2026-12-04',
      '2026-12-05',
      '2026-12-06',
    ]);
  });

  test('startOfIsoWeek for a Sunday is the previous Monday', () {
    expect(
      dateKey(startOfIsoWeek(DateTime(2026, 12, 6, 23, 59))),
      '2026-11-30',
    );
  });

  test('dateKey pads', () {
    expect(dateKey(DateTime(2027, 3, 7)), '2027-03-07');
  });

  group('mondayOfIsoWeek', () {
    final cases = {
      '2026-W49': DateTime(2026, 11, 30),
      '2026-W01': DateTime(2025, 12, 29), // starts in the year before
      '2026-W53': DateTime(2026, 12, 28),
      '2027-W01': DateTime(2027, 1, 4),
      '2025-W01': DateTime(2024, 12, 30),
      '2020-W53': DateTime(2020, 12, 28),
    };
    cases.forEach((week, monday) {
      test('$week → ${dateKey(monday)}', () {
        expect(mondayOfIsoWeek(week), monday);
        expect(isoWeekId(mondayOfIsoWeek(week)), week);
      });
    });

    test('refuses what is not a week', () {
      for (final bad in ['2027-W53', '2026-W00', '2026-W54', '2026-49', '']) {
        expect(() => mondayOfIsoWeek(bad), throwsFormatException, reason: bad);
      }
    });
  });

  test('addIsoWeeks crosses years, including week 53', () {
    expect(addIsoWeeks('2026-W49', 1), '2026-W50');
    expect(addIsoWeeks('2026-W52', 1), '2026-W53');
    expect(addIsoWeeks('2026-W53', 1), '2027-W01');
    expect(addIsoWeeks('2027-W01', -1), '2026-W53');
    expect(addIsoWeeks('2026-W01', -1), '2025-W52');
  });
}
