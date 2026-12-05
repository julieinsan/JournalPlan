import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../data/db/database.dart';
import '../../widgets/ink_checkbox.dart';

/// The to-do block of the daily page for [date].
///
/// - Add: type in the field at the bottom and press Enter (focus stays, so
///   several can be added in a row). Not shown on past days: anything
///   unfinished there has already moved to today.
/// - Check off: the ink checkbox, or Space when it has focus.
/// - Reorder: drag (the handle on Mac, long-press on touch), the row menu,
///   or Alt+↑ / Alt+↓ on a focused row.
/// - Delete: the row menu, swipe left, or Delete / Backspace on a focused
///   row; a snackbar offers Undo.
class TodoCard extends ConsumerStatefulWidget {
  const TodoCard({super.key, required this.date});

  final DateTime date;

  @override
  ConsumerState<TodoCard> createState() => _TodoCardState();
}

class _TodoCardState extends ConsumerState<TodoCard> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode(debugLabel: 'todo-add');

  String get _key => dateKey(widget.date);

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final text = _input.text;
    _input.clear();
    _inputFocus.requestFocus();
    await ref.read(todoRepositoryProvider).add(_key, text);
  }

  void _delete(Todo t) {
    final repo = ref.read(todoRepositoryProvider);
    repo.delete(t.id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Deleted “${t.body}”'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => repo.restore(t.id),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final isPast = widget.date.isBefore(today);
    final todos = ref.watch(todosForDayProvider(_key)).value ?? const [];
    final done = todos.where((t) => t.done).length;
    final repo = ref.read(todoRepositoryProvider);
    final mac = Theme.of(context).platform == TargetPlatform.macOS;

    return Card(
      key: const Key('block-todos'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: 120,
          minWidth: double.infinity,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'To-dos',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (todos.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        '$done of ${todos.length} done',
                        style: text.bodySmall,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              if (todos.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    isPast
                        ? 'Nothing left open on this day.'
                        : 'Nothing planned yet.',
                    style: text.bodyMedium?.copyWith(color: c.inkMuted),
                  ),
                )
              else
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: todos.length,
                  onReorderItem: (from, to) {
                    final ids = [for (final t in todos) t.id];
                    ids.insert(to, ids.removeAt(from));
                    repo.reorder(_key, ids);
                  },
                  itemBuilder: (context, i) {
                    final t = todos[i];
                    return _TodoRow(
                      key: ValueKey(t.id),
                      todo: t,
                      index: i,
                      count: todos.length,
                      today: today,
                      showHandle: mac,
                      onToggle: (v) => repo.setDone(t.id, done: v),
                      onMove: (to) => repo.move(_key, i, to),
                      onDelete: () => _delete(t),
                      onEdit: () => _edit(t),
                      onDue: () => _pickDue(t),
                      onClearDue: () => repo.setDueDate(t.id, null),
                    );
                  },
                ),
              if (!isPast)
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 4),
                  child: TextField(
                    key: const Key('todo-add'),
                    controller: _input,
                    focusNode: _inputFocus,
                    textInputAction: TextInputAction.done,
                    textCapitalization: TextCapitalization.sentences,
                    onSubmitted: (_) => _add(),
                    decoration: InputDecoration(
                      hintText: 'Add a to-do',
                      hintStyle: text.bodyMedium?.copyWith(color: c.inkMuted),
                      prefixIcon: Icon(Icons.add, color: c.inkMuted),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: c.teal),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _edit(Todo t) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _EditDialog(initial: t.body),
    );
    if (result != null) {
      await ref.read(todoRepositoryProvider).editText(t.id, result);
    }
  }

  Future<void> _pickDue(Todo t) async {
    final today = ref.read(todayProvider);
    final initial = t.dueDate != null
        ? DateTime.parse(t.dueDate!)
        : (widget.date.isBefore(today) ? today : widget.date);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 5, 12, 31),
      helpText: 'Due date',
    );
    if (picked != null) {
      await ref.read(todoRepositoryProvider).setDueDate(t.id, dateKey(picked));
    }
  }
}

/// Owns its text controller, so the controller lives until the dialog's
/// closing animation has finished.
class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.initial});
  final String initial;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _ctl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit to-do'),
    content: TextField(
      key: const Key('todo-edit'),
      controller: _ctl,
      autofocus: true,
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _ctl.text),
        child: const Text('Save'),
      ),
    ],
  );
}

enum _Action { edit, due, clearDue, up, down, delete }

class _TodoRow extends StatelessWidget {
  const _TodoRow({
    super.key,
    required this.todo,
    required this.index,
    required this.count,
    required this.today,
    required this.showHandle,
    required this.onToggle,
    required this.onMove,
    required this.onDelete,
    required this.onEdit,
    required this.onDue,
    required this.onClearDue,
  });

  final Todo todo;
  final int index;
  final int count;
  final DateTime today;
  final bool showHandle;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onMove;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final VoidCallback onDue;
  final VoidCallback onClearDue;

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final meta = _meta(context);

    final row = Row(
      children: [
        InkCheckbox(
          value: todo.done,
          onChanged: onToggle,
          semanticLabel: todo.body,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedDefaultTextStyle(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : JpTokens.motionMedium,
                  curve: JpTokens.motionCurve,
                  style: (text.bodyLarge ?? const TextStyle()).copyWith(
                    color: todo.done ? c.inkMuted : c.ink,
                    decoration: todo.done
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                    decorationColor: c.inkMuted,
                  ),
                  child: Text(todo.body),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Wrap(spacing: 12, children: meta),
                ],
              ],
            ),
          ),
        ),
        PopupMenuButton<_Action>(
          tooltip: 'More for “${todo.body}”',
          icon: Icon(Icons.more_horiz, color: c.inkMuted),
          onSelected: (a) => switch (a) {
            _Action.edit => onEdit(),
            _Action.due => onDue(),
            _Action.clearDue => onClearDue(),
            _Action.up => onMove(index - 1),
            _Action.down => onMove(index + 1),
            _Action.delete => onDelete(),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: _Action.edit, child: Text('Edit')),
            PopupMenuItem(
              value: _Action.due,
              child: Text(
                todo.dueDate == null ? 'Set due date…' : 'Change due date…',
              ),
            ),
            if (todo.dueDate != null)
              const PopupMenuItem(
                value: _Action.clearDue,
                child: Text('Remove due date'),
              ),
            if (index > 0)
              const PopupMenuItem(value: _Action.up, child: Text('Move up')),
            if (index < count - 1)
              const PopupMenuItem(
                value: _Action.down,
                child: Text('Move down'),
              ),
            const PopupMenuItem(value: _Action.delete, child: Text('Delete')),
          ],
        ),
        if (showHandle)
          ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox.square(
                dimension: JpTokens.minTapTarget,
                child: Icon(Icons.drag_indicator, color: c.inkMuted, size: 20),
              ),
            ),
          ),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
            onMove(index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
            onMove(index + 1),
        const SingleActivator(LogicalKeyboardKey.delete): onDelete,
        const SingleActivator(LogicalKeyboardKey.backspace): onDelete,
      },
      child: Dismissible(
        key: ValueKey('dismiss-${todo.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onDelete(),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 16),
          child: Icon(Icons.delete_outline, color: c.inkMuted),
        ),
        child: showHandle
            ? row
            : ReorderableDelayedDragStartListener(index: index, child: row),
      ),
    );
  }

  List<Widget> _meta(BuildContext context) {
    final c = context.jp;
    final small = Theme.of(context).textTheme.bodySmall;
    final short = DateFormat('EEE, MMM d');
    final out = <Widget>[];
    if (todo.carriedFrom != null) {
      out.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.redo, size: 14, color: c.inkMuted),
            const SizedBox(width: 4),
            Text(
              'Carried from ${short.format(DateTime.parse(todo.carriedFrom!))}',
              style: small,
            ),
          ],
        ),
      );
    }
    if (todo.dueDate != null) {
      final due = DateTime.parse(todo.dueDate!);
      final overdue = !todo.done && due.isBefore(today);
      final error = Theme.of(context).colorScheme.error;
      out.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_outlined,
              size: 14,
              color: overdue ? error : c.inkMuted,
            ),
            const SizedBox(width: 4),
            Text(
              '${overdue ? 'Overdue' : 'Due'} ${isSameDay(due, today) ? 'today' : short.format(due)}',
              style: overdue ? small?.copyWith(color: error) : small,
            ),
          ],
        ),
      );
    }
    return out;
  }
}
