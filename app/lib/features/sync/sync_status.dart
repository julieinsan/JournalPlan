import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../auth/auth_providers.dart';
import '../../auth/auth_service.dart';
import '../../sync/engine/sync_controller.dart';

/// "Mac", "iPad" or "phone" for a device id like `mac-3f9a1c2e`.
String deviceLabel(String deviceId) {
  final kind = deviceId.split('-').first;
  return switch (kind) {
    'mac' => 'Mac',
    'ipad' => 'iPad',
    'android' => 'phone',
    _ => deviceId,
  };
}

/// "just now", "5 min ago", "at 14:05", "on Dec 3".
String sinceLabel(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (at.year == now.year && at.month == now.month && at.day == now.day) {
    return 'at ${DateFormat.Hm().format(at)}';
  }
  return 'on ${DateFormat.MMMd().format(at)}';
}

/// One-line sync status for the Today footer and Settings. Tapping it
/// opens [SyncDetailsSheet].
class SyncStatusButton extends ConsumerWidget {
  const SyncStatusButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final auth = ref.watch(authStateProvider);
    final status = ref.watch(syncControllerProvider);
    final pending = ref.watch(syncPendingProvider).value ?? 0;
    final now = ref.watch(clockProvider)();

    final (IconData icon, String label, Color color) = switch (status.phase) {
      _ when auth is! SignedIn => (
        Icons.cloud_off_outlined,
        'Offline: edits stay on this device',
        c.inkMuted,
      ),
      SyncPhase.signedOut => (
        Icons.cloud_queue_outlined,
        'Google Drive',
        c.inkMuted,
      ),
      SyncPhase.syncing => (Icons.sync, 'Syncing…', c.inkMuted),
      SyncPhase.synced when pending > 0 => (
        Icons.cloud_upload_outlined,
        '$pending waiting to sync',
        c.inkMuted,
      ),
      SyncPhase.synced => (
        Icons.cloud_done_outlined,
        status.lastSyncAt == null
            ? 'Synced'
            : 'Synced ${sinceLabel(status.lastSyncAt!, now)}',
        c.inkMuted,
      ),
      SyncPhase.offline => (
        Icons.cloud_off_outlined,
        pending > 0 ? 'Offline · $pending waiting' : 'Offline',
        c.inkMuted,
      ),
      SyncPhase.error => (
        Icons.error_outline,
        'Sync problem · details',
        Theme.of(context).colorScheme.error,
      ),
    };

    return Semantics(
      button: true,
      label: '$label. Sync details',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('sync-status'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => showSyncDetails(context),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: context.tapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: color),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showSyncDetails(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => const SyncDetailsSheet(),
);

/// Where sync stands, in words, with "Sync now".
class SyncDetailsSheet extends ConsumerWidget {
  const SyncDetailsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final auth = ref.watch(authStateProvider);
    final status = ref.watch(syncControllerProvider);
    final pending = ref.watch(syncPendingProvider).value ?? 0;
    final now = ref.watch(clockProvider)();
    final controller = ref.read(syncControllerProvider.notifier);
    final signedIn = auth is SignedIn;

    final headline = switch (status.phase) {
      _ when !signedIn => 'Not signed in',
      SyncPhase.signedOut => 'Connecting to Google Drive…',
      SyncPhase.syncing => 'Syncing…',
      SyncPhase.synced => pending > 0 ? 'Waiting to sync' : 'Up to date',
      SyncPhase.offline => 'Offline',
      SyncPhase.error => 'Sync problem',
    };

    Widget row(String label, String value, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(color: c.inkMuted),
            ),
          ),
          Expanded(
            child: Text(value, key: key, style: text.bodyMedium),
          ),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              headline,
              key: const Key('sync-headline'),
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (!signedIn)
              Text(
                'Edits are saved on this device. Sign in from Settings to '
                'sync them with your other devices.',
                style: text.bodyMedium,
              )
            else ...[
              if (auth.email != null) row('Account', auth.email!),
              row(
                'Last synced',
                status.lastSyncAt == null
                    ? 'Not yet on this device'
                    : sinceLabel(status.lastSyncAt!, now),
              ),
              row(
                'Waiting',
                pending == 0
                    ? 'Nothing'
                    : pending == 1
                    ? '1 file'
                    : '$pending files',
                key: const Key('sync-pending'),
              ),
              if (status.error != null &&
                  (status.phase == SyncPhase.offline ||
                      status.phase == SyncPhase.error))
                row('Last error', status.error!, key: const Key('sync-error')),
              if (status.phase == SyncPhase.offline)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Edits stay on this device and go up as soon as Drive '
                    'can be reached.',
                    style: text.bodyMedium?.copyWith(color: c.inkMuted),
                  ),
                ),
              if (status.problems.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Files that couldn’t be read (left as they are in Drive):',
                  style: text.bodyMedium,
                ),
                for (final p in status.problems)
                  Text(
                    '· ${p.path}: ${p.message}',
                    style: text.bodySmall?.copyWith(color: c.inkMuted),
                  ),
              ],
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('sync-now'),
                    onPressed: status.phase == SyncPhase.syncing
                        ? null
                        : controller.syncNow,
                    icon: const Icon(Icons.sync, size: 18),
                    label: const Text('Sync now'),
                  ),
                  TextButton(
                    key: const Key('sync-check-all'),
                    onPressed: status.phase == SyncPhase.syncing
                        ? null
                        : controller.checkEverything,
                    child: const Text('Check everything again'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
