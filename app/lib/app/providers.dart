import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/device_id.dart';
import '../core/hlc.dart';
import '../data/db/database.dart';
import '../data/models/habit_week.dart';
import '../data/repositories/day_repository.dart';
import '../data/repositories/habit_repository.dart';
import '../data/repositories/journal_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/todo_repository.dart';
import '../features/habits/week_chime.dart';

/// "Now", overridable in tests.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Today's date (no time part). Moves on at midnight while the app is open
/// and is re-checked whenever the app comes back to the foreground.
final todayProvider = NotifierProvider<Today, DateTime>(Today.new);

class Today extends Notifier<DateTime> {
  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  @override
  DateTime build() {
    final now = ref.watch(clockProvider);
    _lifecycle ??= AppLifecycleListener(onResume: refresh);
    ref.onDispose(() {
      _timer?.cancel();
      _lifecycle?.dispose();
      _lifecycle = null;
    });
    final today = dateOnly(now());
    _scheduleMidnight(now());
    return today;
  }

  /// Re-reads the clock; a no-op unless the date changed.
  void refresh() {
    final now = ref.read(clockProvider)();
    state = dateOnly(now);
    _scheduleMidnight(now);
  }

  void _scheduleMidnight(DateTime now) {
    _timer?.cancel();
    // Calendar arithmetic so DST days still land on midnight; one second
    // late so the clock is surely past it.
    final next = DateTime(now.year, now.month, now.day + 1, 0, 0, 1);
    _timer = Timer(next.difference(now), refresh);
  }
}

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

/// Database work that must finish before any screen reads data: this
/// install's device id, and the edit clock moved past every stamp already
/// stored (so it never goes backwards, even if the wall clock did).
///
/// It runs after the first frame, behind the starting screen, so a slow or
/// failing database shows a message instead of a blank window.
final startupProvider = FutureProvider<Hlc>((ref) async {
  final db = ref.watch(databaseProvider);
  final hlc = Hlc(
    await ref.watch(deviceIdProvider.future),
    now: ref.watch(clockProvider),
  );
  hlc.observe(await db.latestStamp());
  return hlc;
});

/// The clock that stamps every synced edit. Only read once [startupProvider]
/// is done (the router holds every screen until then).
final hlcProvider = Provider<Hlc>(
  (ref) => ref.watch(startupProvider).requireValue,
);

final todoRepositoryProvider = Provider<TodoRepository>(
  (ref) => TodoRepository(
    ref.watch(databaseProvider),
    ref.watch(hlcProvider),
    now: ref.watch(clockProvider),
  ),
);

/// The to-dos of one day, keyed by date key (`2026-12-03`).
final todosForDayProvider = StreamProvider.family<List<Todo>, String>(
  (ref, date) => ref.watch(todoRepositoryProvider).watchDay(date),
);

/// Open to-do counts for the ISO week containing the given date key.
final openTodoCountsForWeekProvider =
    StreamProvider.family<Map<String, int>, String>((ref, date) {
      final days = isoWeekDays(DateTime.parse(date));
      return ref
          .watch(todoRepositoryProvider)
          .watchOpenCounts(dateKey(days.first), dateKey(days.last));
    });

final habitRepositoryProvider = Provider<HabitRepository>(
  (ref) => HabitRepository(
    ref.watch(databaseProvider),
    ref.watch(hlcProvider),
    now: ref.watch(clockProvider),
  ),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(databaseProvider)),
);

/// The habit library: every habit not deleted, active ones first.
final habitLibraryProvider = StreamProvider<List<Habit>>(
  (ref) => ref.watch(habitRepositoryProvider).watchLibrary(),
);

/// The habit grid for the ISO week containing the given date key.
final habitWeekProvider = StreamProvider.family<HabitWeek, String>(
  (ref, date) => ref.watch(habitRepositoryProvider).watchWeek(date),
);

/// Whether the week-complete chime is on (this device only).
final weekChimeEnabledProvider = StreamProvider<bool>(
  (ref) => ref
      .watch(settingsRepositoryProvider)
      .watchBool(SettingsRepository.weekChimeKey, fallback: true),
);

final chimeProvider = Provider<Chime>((ref) => AssetChime());

final journalRepositoryProvider = Provider<JournalRepository>(
  (ref) => JournalRepository(
    ref.watch(databaseProvider),
    ref.watch(hlcProvider),
    now: ref.watch(clockProvider),
  ),
);

final dayRepositoryProvider = Provider<DayRepository>(
  (ref) => DayRepository(
    ref.watch(databaseProvider),
    ref.watch(hlcProvider),
    now: ref.watch(clockProvider),
  ),
);

/// Mood and gratitude of one day, keyed by date key; null before either
/// is set.
final dayProvider = StreamProvider.family<Day?, String>(
  (ref, date) => ref.watch(dayRepositoryProvider).watchDay(date),
);
