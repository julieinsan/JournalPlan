import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/autosave.dart';
import '../../core/dates.dart';
import '../../data/repositories/day_repository.dart';
import '../../data/db/database.dart';
import 'guiding_questions.dart';
import 'journal_merge_screen.dart';

/// The journal block of the daily page for [date]: the day's guiding
/// question, free writing in the serif, then mood (1–5) and one
/// gratitude line.
///
/// Writing saves itself: 0.8 s after typing pauses (at least every 5 s
/// while typing goes on), and at once when the field loses focus, another
/// day is chosen, or the app goes to the background or quits. Today and
/// earlier days can be written; days still to come can't.
///
/// Give it a key per date so each day gets its own editor state.
class JournalCard extends ConsumerStatefulWidget {
  const JournalCard({super.key, required this.date});

  final DateTime date;

  static const moodLabels = ['rough', 'low', 'okay', 'good', 'great'];
  static const _moodIcons = [
    Icons.sentiment_very_dissatisfied_outlined,
    Icons.sentiment_dissatisfied_outlined,
    Icons.sentiment_neutral_outlined,
    Icons.sentiment_satisfied_outlined,
    Icons.sentiment_very_satisfied_outlined,
  ];

  @override
  ConsumerState<JournalCard> createState() => _JournalCardState();
}

const double _labelWidth = 104;

class _JournalCardState extends ConsumerState<JournalCard> {
  final _body = TextEditingController();
  final _gratitude = TextEditingController();
  final _bodyFocus = FocusNode(debugLabel: 'journal-body');
  final _gratitudeFocus = FocusNode(debugLabel: 'journal-gratitude');
  Autosave? _bodySave;
  Autosave? _gratitudeSave;
  late final AppLifecycleListener _lifecycle;

  String get _key => dateKey(widget.date);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: _flush,
      onHide: _flush,
      onPause: _flush,
      onExitRequested: () async {
        await _flush();
        return AppExitResponse.exit;
      },
    );
    _bodyFocus.addListener(() {
      if (!_bodyFocus.hasFocus) _bodySave?.flush();
    });
    _gratitudeFocus.addListener(() {
      if (!_gratitudeFocus.hasFocus) _gratitudeSave?.flush();
    });
    _load();
  }

  /// The stamp of the entry version the text field stands on; saves pass
  /// it so a version that arrived by sync meanwhile is kept, not
  /// overwritten unseen.
  String? _base;
  StreamSubscription<JournalEntry?>? _entrySub;
  StreamSubscription<Day?>? _daySub;

  /// Reads the stored text; from then on the fields own it, except that
  /// edits arriving by sync replace text that has no unsaved typing.
  Future<void> _load() async {
    // Captured here: ref can't be used in dispose, where the last save runs.
    final journal = ref.read(journalRepositoryProvider);
    final days = ref.read(dayRepositoryProvider);
    final key = _key;
    final (row, day) = await (journal.entryRow(key), days.day(key)).wait;
    if (!mounted) return;
    final body = row == null || row.deletedAt != null ? '' : row.bodyMarkdown;
    setState(() {
      _base = row?.updatedAt;
      _body.text = body;
      _gratitude.text = day?.gratitude ?? '';
      _bodySave = Autosave(
        initial: body,
        save: (v) async => _base = await journal.save(key, v, basedOn: _base),
      );
      _gratitudeSave = Autosave(
        initial: _gratitude.text,
        save: (v) => days.setGratitude(key, v),
      );
    });
    _entrySub = journal.watchEntryRow(key).listen(_entryChanged);
    _daySub = days.watchDay(key).listen(_dayChanged);
  }

  void _entryChanged(JournalEntry? row) {
    final save = _bodySave;
    if (row == null || row.updatedAt == _base || save == null) return;
    if (!save.idle) return; // the next save keeps it as a conflict copy
    final body = row.deletedAt != null ? '' : row.bodyMarkdown;
    _base = row.updatedAt;
    if (body == _body.text) return;
    save.replaced(body);
    _replaceText(_body, body);
  }

  void _dayChanged(Day? day) {
    final save = _gratitudeSave;
    final value = day?.gratitude ?? '';
    if (save == null || !save.idle || value == _gratitude.text) return;
    save.replaced(value);
    _replaceText(_gratitude, value);
  }

  /// Swaps the text, keeping the cursor where it was if it still fits.
  static void _replaceText(TextEditingController c, String text) {
    final offset = c.selection.baseOffset.clamp(0, text.length);
    c.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  Future<void> _flush() async {
    await Future.wait([
      if (_bodySave != null) _bodySave!.flush(),
      if (_gratitudeSave != null) _gratitudeSave!.flush(),
    ]);
  }

  @override
  void dispose() {
    // Leaving the day (or the screen): store what's typed. The repository
    // and database outlive this widget, so the save completes.
    _flush();
    _entrySub?.cancel();
    _daySub?.cancel();
    _bodySave?.dispose();
    _gratitudeSave?.dispose();
    _lifecycle.dispose();
    _body.dispose();
    _gratitude.dispose();
    _bodyFocus.dispose();
    _gratitudeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jp;
    final text = Theme.of(context).textTheme;
    final today = ref.watch(todayProvider);
    final upcoming = widget.date.isAfter(today);
    final loaded = _bodySave != null;

    final Widget content;
    if (upcoming) {
      content = Text(
        'Come back on ${DateFormat.EEEE().format(widget.date)} to write.',
        style: text.bodyMedium?.copyWith(color: c.inkMuted),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            guidingQuestionFor(widget.date),
            key: const Key('journal-question'),
            style: text.bodyLarge?.copyWith(
              fontStyle: FontStyle.italic,
              color: c.inkMuted,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('journal-body'),
            controller: _body,
            focusNode: _bodyFocus,
            readOnly: !loaded,
            onChanged: (v) => _bodySave?.changed(v),
            maxLines: null,
            minLines: 6,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            style: text.bodyLarge?.copyWith(height: 1.5),
            decoration: InputDecoration(
              hintText: 'Write freely…',
              hintStyle: text.bodyLarge?.copyWith(
                height: 1.5,
                color: c.inkMuted,
              ),
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: c.hairline),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              // Labels beside the controls when there's room for a label
              // column plus five faces; above them on narrow phones.
              final stacked =
                  box.maxWidth < _labelWidth + 5 * context.tapTarget + 8;
              Widget labelled(String label, Widget child) {
                final l = Text(label, style: text.labelLarge);
                return stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [const SizedBox(height: 4), l, child],
                      )
                    : Row(
                        children: [
                          SizedBox(width: _labelWidth, child: l),
                          Expanded(child: child),
                        ],
                      );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  labelled('Mood', _MoodRow(date: _key, spread: stacked)),
                  const SizedBox(height: 4),
                  labelled(
                    'Grateful for',
                    TextField(
                      key: const Key('journal-gratitude'),
                      controller: _gratitude,
                      focusNode: _gratitudeFocus,
                      readOnly: !loaded,
                      onChanged: (v) => _gratitudeSave?.changed(v),
                      onSubmitted: (_) => _gratitudeSave?.flush(),
                      // One line of text that may wrap on a phone. Not
                      // maxLines: 1, which would drop a pasted line break
                      // instead of turning it into a space.
                      minLines: 1,
                      maxLines: 3,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [
                        FilteringTextInputFormatter.deny(
                          RegExp(r'[\r\n]+'),
                          replacementString: ' ',
                        ),
                      ],
                      style: text.bodyLarge,
                      decoration: InputDecoration(
                        hintText: 'One thing, big or small',
                        hintStyle: text.bodyLarge?.copyWith(color: c.inkMuted),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      );
    }

    return Card(
      key: const Key('block-journal'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: 160,
          minWidth: double.infinity,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Journal',
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (_bodySave != null) _SaveStatus(_bodySave!.status),
                ],
              ),
              const SizedBox(height: 12),
              if (!upcoming) JournalConflictBanner(date: _key),
              content,
            ],
          ),
        ),
      ),
    );
  }
}

/// "Saved" once a save lands; quiet while typing.
class _SaveStatus extends StatelessWidget {
  const _SaveStatus(this.status);

  final ValueListenable<AutosaveStatus> status;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return ValueListenableBuilder(
      valueListenable: status,
      builder: (context, s, _) => Semantics(
        liveRegion: true,
        child: Text(
          switch (s) {
            AutosaveStatus.saved => 'Saved',
            AutosaveStatus.failed =>
              'Couldn’t save. Retrying on your next edit.',
            _ => '',
          },
          key: const Key('journal-status'),
          style: style,
        ),
      ),
    );
  }
}

/// Five faces, 1 (rough) to 5 (great). Tapping the chosen one clears it.
/// [spread] spaces them across the full width (phones).
class _MoodRow extends ConsumerWidget {
  const _MoodRow({required this.date, required this.spread});

  final String date;
  final bool spread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.jp;
    final mood = ref.watch(dayProvider(date)).value?.mood;
    final repo = ref.read(dayRepositoryProvider);
    final size = context.tapTarget;

    return Row(
      mainAxisAlignment: spread
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.start,
      children: [
        for (var m = minMood; m <= maxMood; m++)
          Builder(
            builder: (context) {
              final selected = mood == m;
              final label =
                  'Mood $m of $maxMood: ${JournalCard.moodLabels[m - 1]}';
              return Semantics(
                selected: selected,
                child: IconButton(
                  key: Key('mood-$m'),
                  tooltip: label,
                  isSelected: selected,
                  onPressed: () => repo.setMood(date, selected ? null : m),
                  icon: Icon(JournalCard._moodIcons[m - 1]),
                  style: IconButton.styleFrom(
                    fixedSize: Size.square(size),
                    minimumSize: Size.square(size),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: selected ? c.paper : c.inkMuted,
                    backgroundColor: selected ? c.ink : Colors.transparent,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
