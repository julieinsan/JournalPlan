import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/hlc.dart';
import '../../data/db/database.dart';
import '../sync/sync_status.dart';

/// Unresolved conflict copies of a day's journal entry (date key).
final journalConflictsProvider =
    StreamProvider.family<List<JournalEntry>, String>(
      (ref, date) => ref.watch(journalRepositoryProvider).watchConflicts(date),
    );

/// The entry row of a day (tombstoned or not), for the merge view.
final journalEntryRowProvider = StreamProvider.family<JournalEntry?, String>(
  (ref, date) => ref.watch(journalRepositoryProvider).watchEntryRow(date),
);

/// Shown at the top of the journal card while a day has conflict copies.
class JournalConflictBanner extends ConsumerWidget {
  const JournalConflictBanner({super.key, required this.date});

  /// Date key.
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copies = ref.watch(journalConflictsProvider(date)).value ?? const [];
    if (copies.isEmpty) return const SizedBox.shrink();
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        key: const Key('journal-conflict-banner'),
        color: c.coral.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            children: [
              Icon(Icons.merge_type, size: 20, color: c.ink),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  copies.length == 1
                      ? 'Merge needed: this entry was also edited on '
                            'the ${deviceLabel(copies.first.deviceId)}.'
                      : 'Merge needed: ${copies.length} other versions of '
                            'this entry.',
                  style: text.bodyMedium,
                ),
              ),
              TextButton(
                key: const Key('journal-conflict-open'),
                onPressed: () => context.go(Routes.journalMergeFor(date)),
                child: const Text('Compare'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Side-by-side merge of a journal entry and its conflict copies, one copy
/// at a time: keep this one, keep the other, or keep both (this one, then
/// the other). Wide screens show the two versions side by side; phones
/// stack them.
class JournalMergeScreen extends ConsumerWidget {
  const JournalMergeScreen({super.key, required this.date});

  /// Date key.
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copies = ref.watch(journalConflictsProvider(date));
    final entry = ref.watch(journalEntryRowProvider(date));
    final day = DateTime.parse(date);

    void back() => context.go(Routes.today);

    return Scaffold(
      appBar: AppBar(
        title: Text('Merge · ${DateFormat.MMMMEEEEd().format(day)}'),
        leading: BackButton(onPressed: back),
      ),
      body: switch ((copies, entry)) {
        (AsyncData(value: final list), AsyncData(value: final main)) =>
          list.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Nothing left to merge.'),
                      const SizedBox(height: 12),
                      FilledButton(
                        key: const Key('merge-done'),
                        onPressed: back,
                        child: const Text('Back to today'),
                      ),
                    ],
                  ),
                )
              : _MergeOne(
                  date: date,
                  entry: main,
                  copy: list.first,
                  remaining: list.length,
                ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _MergeOne extends ConsumerWidget {
  const _MergeOne({
    required this.date,
    required this.entry,
    required this.copy,
    required this.remaining,
  });

  final String date;
  final JournalEntry? entry;
  final JournalEntry copy;
  final int remaining;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(journalRepositoryProvider);
    final mine = entry == null || entry!.deletedAt != null
        ? ''
        : entry!.bodyMarkdown;
    final other = copy.bodyMarkdown;

    Future<void> keep(String body) =>
        repo.resolveConflict(date, copyId: copy.id, body: body);

    final a = _Version(
      key: const Key('merge-entry'),
      title: 'Current entry',
      subtitle: entry == null ? null : _written(entry!),
      body: mine,
    );
    final b = _Version(
      key: const Key('merge-copy'),
      title: 'Other version',
      subtitle: _written(copy),
      body: other,
    );

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 700;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              remaining > 1
                  ? 'This entry was edited on two devices before they could '
                        'sync. $remaining versions to go through.'
                  : 'This entry was edited on two devices before they could '
                        'sync. Both versions are kept until you choose.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (wide)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: a),
                    const SizedBox(width: 16),
                    Expanded(child: b),
                  ],
                ),
              )
            else ...[
              a,
              const SizedBox(height: 12),
              b,
            ],
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('merge-keep-both'),
                  onPressed: () => keep(
                    mine.trim().isEmpty
                        ? other
                        : '${mine.trimRight()}\n\n$other',
                  ),
                  child: const Text('Keep both'),
                ),
                OutlinedButton(
                  key: const Key('merge-keep-entry'),
                  onPressed: () => keep(mine),
                  child: const Text('Keep current'),
                ),
                OutlinedButton(
                  key: const Key('merge-keep-copy'),
                  onPressed: () => keep(other),
                  child: const Text('Keep other'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '“Keep both” puts the other version under the current one; '
              'edit the result in the journal afterwards.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.jp.inkMuted),
            ),
          ],
        );
      },
    );
  }

  static String _written(JournalEntry e) {
    final p = Hlc.parse(e.updatedAt);
    final when = p == null
        ? ''
        : ', ${DateFormat.MMMd().add_Hm().format(DateTime.fromMillisecondsSinceEpoch(p.ms))}';
    return 'Written on the ${deviceLabel(e.deviceId)}$when';
  }
}

class _Version extends StatelessWidget {
  const _Version({
    super.key,
    required this.title,
    required this.subtitle,
    required this.body,
  });

  final String title;
  final String? subtitle;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = context.jp;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: text.bodySmall?.copyWith(color: c.inkMuted),
              ),
            const SizedBox(height: 12),
            SelectableText(
              body.isEmpty ? '(empty)' : body,
              style: text.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
