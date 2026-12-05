import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/db/database.dart';
import '../../data/models/habit_week.dart';

/// What the habit editor returns.
typedef HabitDraft = ({String name, int daysOfWeek, int targetCount});

/// Opens the add / edit habit dialog. Returns null if cancelled.
Future<HabitDraft?> showHabitEditor(BuildContext context, {Habit? habit}) =>
    showDialog<HabitDraft>(
      context: context,
      builder: (_) => HabitEditorDialog(habit: habit),
    );

/// Name, days of the week (at least one) and times per day (1–20).
class HabitEditorDialog extends StatefulWidget {
  const HabitEditorDialog({super.key, this.habit});

  final Habit? habit;

  @override
  State<HabitEditorDialog> createState() => _HabitEditorDialogState();
}

class _HabitEditorDialogState extends State<HabitEditorDialog> {
  late final _name = TextEditingController(text: widget.habit?.name ?? '');
  late int _days = widget.habit?.daysOfWeek ?? everyDay;
  late int _target = widget.habit?.targetCount ?? 1;

  static const _labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _names = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && _days & everyDay != 0;

  void _save() {
    if (!_valid) return;
    Navigator.pop<HabitDraft>(context, (
      name: _name.text.trim(),
      daysOfWeek: _days,
      targetCount: _target,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final label = text.labelLarge?.copyWith(color: c.inkMuted);

    return AlertDialog(
      title: Text(widget.habit == null ? 'New habit' : 'Edit habit'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('habit-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(60)],
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'Read 20 minutes',
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 20),
              Text('Days', style: label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < 7; i++)
                    FilterChip(
                      key: Key('habit-day-$i'),
                      label: Text(_labels[i]),
                      tooltip: _names[i],
                      showCheckmark: false,
                      selected: _days & (1 << i) != 0,
                      selectedColor: c.teal.withValues(alpha: 0.22),
                      side: BorderSide(
                        color: _days & (1 << i) != 0 ? c.teal : c.hairline,
                      ),
                      onSelected: (on) => setState(
                        () => _days = on ? _days | (1 << i) : _days & ~(1 << i),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _days & everyDay == 0
                    ? 'Pick at least one day.'
                    : describeDays(_days),
                style: text.bodySmall?.copyWith(
                  color: _days & everyDay == 0
                      ? Theme.of(context).colorScheme.error
                      : c.inkMuted,
                ),
              ),
              const SizedBox(height: 20),
              Text('Times per day', style: label),
              Row(
                children: [
                  IconButton(
                    key: const Key('habit-target-minus'),
                    tooltip: 'Fewer',
                    onPressed: _target > 1
                        ? () => setState(() => _target--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text(
                      '$_target',
                      key: const Key('habit-target'),
                      textAlign: TextAlign.center,
                      style: text.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const Key('habit-target-plus'),
                    tooltip: 'More',
                    onPressed: _target < maxHabitTarget
                        ? () => setState(() => _target++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      describeTarget(_target),
                      style: text.bodySmall?.copyWith(color: c.inkMuted),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('habit-save'),
          onPressed: _valid ? _save : null,
          child: Text(widget.habit == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
