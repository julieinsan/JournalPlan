/// Android's periodic background sync (BUILD-PLAN §2.3 "Triggers"): a
/// WorkManager job about every hour, when the OS lets it run and there is a
/// network. It is a bonus: sync on open and resume is what the app relies
/// on, because Android may delay or skip background work.
///
/// The job runs in its own isolate with no UI. It opens the same database
/// (shared across isolates), signs in silently, and runs one sync. If the
/// silent sign-in needs a screen, the job simply does nothing.
library;

import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../../auth/auth_service.dart';
import '../../auth/mobile_auth_service.dart';
import '../../core/device_id.dart';
import '../../core/hlc.dart';
import '../../core/oauth_config.dart';
import '../../data/db/database.dart';
import '../drive/google_drive_gateway.dart';
import 'sync_engine.dart';

const backgroundSyncTask = 'journalplan.sync';

@pragma('vm:entry-point')
void backgroundSyncDispatcher() {
  Workmanager().executeTask((task, input) async {
    DartPluginRegistrant.ensureInitialized();
    final db = AppDatabase.open();
    try {
      final auth = MobileAuthService(
        config: const OAuthConfig.fromEnvironment(),
      );
      await auth.restore();
      if (auth.state is! SignedIn) return true; // nothing to do without UI
      final hlc = Hlc(await loadDeviceId(db))..observe(await db.latestStamp());
      final report = await SyncEngine(
        db: db,
        drive: GoogleDriveGateway(auth.client()),
        hlc: hlc,
      ).sync();
      debugPrint('Background sync: $report');
      return true;
    } on Object catch (e) {
      debugPrint('Background sync failed: $e');
      return false; // WorkManager retries with backoff
    } finally {
      await db.close();
    }
  });
}

/// Registers the periodic job on Android; elsewhere does nothing. Safe to
/// call on every launch: an existing job is kept as it is.
Future<void> scheduleBackgroundSync() async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    await Workmanager().initialize(backgroundSyncDispatcher);
    await Workmanager().registerPeriodicTask(
      backgroundSyncTask,
      backgroundSyncTask,
      frequency: const Duration(hours: 1),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } on Object catch (e) {
    debugPrint('Could not schedule background sync: $e');
  }
}
