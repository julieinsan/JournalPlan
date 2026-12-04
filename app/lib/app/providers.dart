import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/dates.dart';
import '../core/device_id.dart';
import '../data/db/database.dart';

/// "Now", overridable in tests.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Today's date (no time part).
final todayProvider = Provider<DateTime>(
  (ref) => dateOnly(ref.watch(clockProvider)()),
);

/// The day shown on the Today screen; the week strip changes it.
final selectedDateProvider = NotifierProvider<SelectedDate, DateTime>(
  SelectedDate.new,
);

class SelectedDate extends Notifier<DateTime> {
  @override
  DateTime build() => ref.watch(todayProvider);

  void select(DateTime d) => state = dateOnly(d);
}

/// The app database. Overridden in main() and in tests.
final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden');
});

/// This install's id, e.g. `mac-3f9a1c2e`.
final deviceIdProvider = FutureProvider<String>(
  (ref) => loadDeviceId(ref.watch(databaseProvider)),
);
