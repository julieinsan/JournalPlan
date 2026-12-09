import 'package:drift/drift.dart';

import 'database.dart';

/// Queues Drive files for the sync engine to upload (BUILD-PLAN §1.2 rule
/// 2). Repositories call this inside the transaction that changed the
/// rows. A file already queued gets its `version` bumped, which tells an
/// upload in progress that there is something newer to send.
Future<void> enqueueFiles(
  AppDatabase db,
  Iterable<String> paths,
  DateTime at,
) async {
  for (final p in paths.toSet()) {
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(filePath: p, enqueuedAt: at),
          onConflict: DoUpdate(
            (old) => OutboxCompanion.custom(
              version: old.version + const Constant(1),
              enqueuedAt: Variable(at),
            ),
            target: [db.outbox.filePath],
          ),
        );
  }
}
