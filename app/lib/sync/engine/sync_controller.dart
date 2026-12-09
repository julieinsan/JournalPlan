/// When to sync, and what the app shows about it (BUILD-PLAN §2.3
/// "Triggers"; the status indicator of M1.6).
///
/// - On launch (once startup and sign-in are done) and on resume.
/// - 5 s after the last edit settles (the outbox stops changing).
/// - Every 30 s while the app is in front. The spec's 15 minutes would
///   miss the Phase 1 gate ("edits appear on the others within 1 minute");
///   when nothing changed, a poll is one small `changes.list` call.
/// - When the app goes to the background, so edits leave before Android
///   or iPadOS suspends it.
/// - On Android, also from a periodic background job (`background_sync.dart`).
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show BaseAggregate;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../app/providers.dart';
import '../../auth/auth_providers.dart';
import '../../auth/auth_service.dart';
import '../drive/drive_gateway.dart';
import 'sync_engine.dart';

enum SyncPhase {
  /// Not signed in (or "Not now" on the sign-in screen).
  signedOut,

  /// Signed in; nothing running, and the last sync went through.
  synced,
  syncing,

  /// The last attempt couldn't reach Drive. Edits wait in the outbox.
  offline,

  /// The last attempt failed for another reason; see [SyncStatus.error].
  error,
}

class SyncStatus {
  const SyncStatus({
    required this.phase,
    this.lastSyncAt,
    this.error,
    this.problems = const [],
  });

  final SyncPhase phase;

  /// When a sync last finished cleanly (this session or before).
  final DateTime? lastSyncAt;

  /// What went wrong last time, in words.
  final String? error;

  /// Files that couldn't be read, from the last sync.
  final List<SyncProblem> problems;

  SyncStatus copyWith({
    SyncPhase? phase,
    DateTime? lastSyncAt,
    String? error,
    List<SyncProblem>? problems,
  }) => SyncStatus(
    phase: phase ?? this.phase,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    error: error,
    problems: problems ?? this.problems,
  );
}

/// How many files wait to be uploaded.
final syncPendingProvider = StreamProvider<int>((ref) {
  final db = ref.watch(databaseProvider);
  final count = db.outbox.id.count();
  return (db.selectOnly(
    db.outbox,
  )..addColumns([count])).watchSingle().map((r) => r.read(count) ?? 0);
});

/// The engine, once the database is ready and Drive is signed in.
final syncEngineProvider = Provider<SyncEngine?>((ref) {
  if (!ref.watch(startupProvider).hasValue) return null;
  final DriveGateway? drive;
  try {
    drive = ref.watch(driveGatewayProvider);
  } on Object {
    return null;
  }
  if (drive == null) return null;
  return SyncEngine(
    db: ref.watch(databaseProvider),
    drive: drive,
    hlc: ref.watch(hlcProvider),
    now: ref.watch(clockProvider),
  );
});

final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(
  SyncController.new,
);

class SyncController extends Notifier<SyncStatus> {
  static const settleDelay = Duration(seconds: 5);
  static const pollInterval = Duration(seconds: 30);

  Timer? _settle;
  Timer? _poll;
  AppLifecycleListener? _lifecycle;
  Future<void>? _running;
  bool _again = false;
  bool _fullPull = false;
  bool _foreground = true;

  @override
  SyncStatus build() {
    final engine = ref.watch(syncEngineProvider);
    ref.onDispose(() {
      _settle?.cancel();
      _poll?.cancel();
      _lifecycle?.dispose();
      _lifecycle = null;
    });
    if (engine == null) {
      return const SyncStatus(phase: SyncPhase.signedOut);
    }

    _lifecycle = AppLifecycleListener(
      onResume: () {
        _foreground = true;
        _startPoll();
        syncNow();
      },
      onHide: () {
        _foreground = false;
        _poll?.cancel();
        syncNow();
      },
    );
    // Any change to the outbox (an edit) restarts the settle timer.
    ref.listen(syncPendingProvider, (_, next) {
      if ((next.value ?? 0) == 0) return;
      _settle?.cancel();
      _settle = Timer(settleDelay, syncNow);
    });
    _startPoll();
    Future.microtask(syncNow);
    _loadLastSync();
    return const SyncStatus(phase: SyncPhase.syncing);
  }

  void _startPoll() {
    _poll?.cancel();
    if (_foreground) _poll = Timer.periodic(pollInterval, (_) => syncNow());
  }

  Future<void> _loadLastSync() async {
    final db = ref.read(databaseProvider);
    final row = await (db.select(
      db.syncState,
    )..where((s) => s.key.equals(SyncStateKeys.lastSyncAt))).getSingleOrNull();
    final at = row == null ? null : DateTime.tryParse(row.value)?.toLocal();
    if (at != null && ref.mounted && state.lastSyncAt == null) {
      state = state.copyWith(lastSyncAt: at, error: state.error);
    }
  }

  /// Syncs now; if a sync is running, runs once more after it.
  Future<void> syncNow() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  /// Re-reads every file in Drive on the next sync ("Check everything
  /// again"), then syncs.
  Future<void> checkEverything() {
    _fullPull = true;
    return syncNow();
  }

  Future<void> _loop() async {
    do {
      _again = false;
      await _once();
    } while (_again && ref.mounted);
  }

  Future<void> _once() async {
    final engine = ref.read(syncEngineProvider);
    if (engine == null || !ref.mounted) return;
    _settle?.cancel();
    state = state.copyWith(
      phase: SyncPhase.syncing,
      error: state.error,
      problems: state.problems,
    );
    try {
      if (_fullPull) {
        _fullPull = false;
        await engine.resetPull();
      }
      final report = await engine.sync();
      if (!ref.mounted) return;
      state = SyncStatus(
        phase: SyncPhase.synced,
        lastSyncAt: ref.read(clockProvider)(),
        problems: report.problems,
      );
    } on DriveAuthException {
      if (!ref.mounted) return;
      await ref.read(authServiceProvider).handleRejectedTokens();
    } on Object catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: _isOffline(e) ? SyncPhase.offline : SyncPhase.error,
        error: _describe(e),
      );
    }
  }

  static bool _isOffline(Object e) =>
      e is SocketException ||
      e is http.ClientException ||
      e is TimeoutException ||
      e is HandshakeException;

  static String _describe(Object e) => switch (e) {
    SocketException(:final message) => 'No connection ($message).',
    http.ClientException(:final message) => 'No connection ($message).',
    TimeoutException() => 'Drive took too long to answer.',
    _ => '$e',
  };
}

/// Whether the app should show sync at all: signed in, not "Not now".
bool syncAvailable(AuthState auth) => auth is SignedIn;
