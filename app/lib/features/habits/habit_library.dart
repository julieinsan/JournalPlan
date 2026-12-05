import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../data/db/database.dart';
import '../../data/models/habit_week.dart';
import '../../data/repositories/settings_repository.dart';
import 'habit_editor.dart';

enum _Action { edit, archive, restore, delete }

/// The habit library section of Settings: add, edit, archive, restore and
/// delete habits, and the switch for the week-complete chime.
class HabitLibrarySection extends ConsumerWidget {
  const HabitLibrarySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final habits = ref.watch(habitLibraryProvider).value ?? const <Habit>[];
    final active = habits.where((h) => !h.archived).toList();
    final archived = habits.where((h) => h.archived).toList();
    final chime = ref.watch(weekChimeEnabledProvider).value ?? true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Habits',
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (active.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      'No habits yet. Each one you add shows on the daily '
                      'page on its days.',
                      style: TextStyle(color: c.inkMuted),
                    ),
                  ),
                for (final h in active) _tile(context, ref, h),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('library-add'),
                      onPressed: () => _add(context, ref),
                      style: TextButton.styleFrom(foregroundColor: c.ink),
                      icon: const Icon(Icons.add),
                      label: const Text('Add habit'),
                    ),
                  ),
                ),
                if (archived.isNotEmpty)
                  ExpansionTile(
                    key: const Key('library-archived'),
                    title: Text('Archived (${archived.length})'),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    children: [
                      for (final h in archived) _tile(context, ref, h),
                    ],
                  ),
                Divider(height: 1, color: c.hairline),
                SwitchListTile(
                  key: const Key('week-chime-switch'),
                  title: const Text('Chime when the week is complete'),
                  subtitle: const Text(
                    'A soft sound when every habit is done on every '
                    'scheduled day. This device only.',
                  ),
                  value: chime,
                  onChanged: (v) => ref
                      .read(settingsRepositoryProvider)
                      .setBool(SettingsRepository.weekChimeKey, v),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, Habit h) {
    final c = context.jp;
    return ListTile(
      key: ValueKey('library-${h.id}'),
      title: Text(
        h.name,
        style: h.archived ? TextStyle(color: c.inkMuted) : null,
      ),
      subtitle: Text(
        '${describeDays(h.daysOfWeek)} · ${describeTarget(h.targetCount)}',
      ),
      onTap: h.archived ? null : () => _edit(context, ref, h),
      trailing: PopupMenuButton<_Action>(
        tooltip: 'More for “${h.name}”',
        icon: Icon(Icons.more_horiz, color: c.inkMuted),
        onSelected: (a) {
          final repo = ref.read(habitRepositoryProvider);
          switch (a) {
            case _Action.edit:
              _edit(context, ref, h);
            case _Action.archive:
              repo.archive(h.id);
            case _Action.restore:
              repo.unarchive(h.id);
            case _Action.delete:
              repo.delete(h.id);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text('Deleted “${h.name}”'),
                    action: SnackBarAction(
                      label: 'Undo',
                      onPressed: () => repo.restore(h.id),
                    ),
                  ),
                );
          }
        },
        itemBuilder: (_) => h.archived
            ? const [
                PopupMenuItem(value: _Action.restore, child: Text('Restore')),
                PopupMenuItem(value: _Action.delete, child: Text('Delete')),
              ]
            : const [
                PopupMenuItem(value: _Action.edit, child: Text('Edit')),
                PopupMenuItem(value: _Action.archive, child: Text('Archive')),
              ],
      ),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final d = await showHabitEditor(context);
    if (d == null) return;
    await ref
        .read(habitRepositoryProvider)
        .add(d.name, daysOfWeek: d.daysOfWeek, targetCount: d.targetCount);
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Habit h) async {
    final d = await showHabitEditor(context, habit: h);
    if (d == null) return;
    await ref
        .read(habitRepositoryProvider)
        .edit(
          h.id,
          name: d.name,
          daysOfWeek: d.daysOfWeek,
          targetCount: d.targetCount,
        );
  }
}
