import 'dart:async';

import 'package:flutter/foundation.dart';

enum AutosaveStatus {
  /// Nothing typed since the text was loaded.
  idle,

  /// Typed, not yet saved.
  pending,

  /// A save is running.
  saving,

  /// Everything typed is saved.
  saved,

  /// The last save failed; the text is kept and retried on the next edit
  /// or flush.
  failed,
}

/// Debounced saving for a text field.
///
/// - [changed] on every edit. The save runs [delay] after the last edit,
///   and at least every [maxWait] while edits keep coming, so a crash in
///   the middle of a long burst of typing loses at most a few seconds.
/// - [flush] saves now (on focus loss, leaving the day, the app going to
///   the background or quitting) and completes once everything typed so
///   far is stored.
/// - Saves run one at a time, in order, always with the latest text.
///   Text equal to what was last saved is not saved again.
class Autosave {
  Autosave({
    required this._save,
    required String initial,
    this.delay = const Duration(milliseconds: 800),
    this.maxWait = const Duration(seconds: 5),
  }) : _lastSaved = initial;

  final Future<void> Function(String value) _save;
  final Duration delay;
  final Duration maxWait;

  final ValueNotifier<AutosaveStatus> status = ValueNotifier(
    AutosaveStatus.idle,
  );

  String _lastSaved;
  String? _pending;
  Timer? _debounce;
  Timer? _ceiling;
  Future<void> _chain = Future.value();
  bool _disposed = false;

  /// True while some typed text is not yet stored.
  bool get dirty => _pending != null;

  void changed(String value) {
    if (_disposed) return;
    if (value == _lastSaved && !_saving) {
      // Typed and undone: nothing to save.
      _pending = null;
      _cancelTimers();
      if (status.value == AutosaveStatus.pending) {
        status.value = AutosaveStatus.idle;
      }
      return;
    }
    _pending = value;
    status.value = AutosaveStatus.pending;
    _debounce?.cancel();
    _debounce = Timer(delay, _run);
    _ceiling ??= Timer(maxWait, _run);
  }

  /// True when nothing is typed-but-unsaved and no save is running: the
  /// text can be replaced from outside (an edit that arrived by sync).
  bool get idle => _pending == null && !_saving;

  /// The stored text changed elsewhere (sync); [value] is now the saved
  /// text. Only call when [idle].
  void replaced(String value) {
    assert(idle, 'replaced() while edits are unsaved');
    _lastSaved = value;
  }

  /// Saves any unsaved text now.
  Future<void> flush() {
    _run();
    return _chain;
  }

  /// Stops the timers. Call [flush] first if the text should be kept; an
  /// already started save still finishes.
  void dispose() {
    _disposed = true;
    _cancelTimers();
    status.dispose();
  }

  int _inFlight = 0;
  bool get _saving => _inFlight > 0;

  void _run() {
    _cancelTimers();
    final value = _pending;
    if (value == null) return;
    _pending = null;
    _inFlight++;
    _setStatus(AutosaveStatus.saving);
    _chain = _chain.then((_) async {
      try {
        if (value != _lastSaved) await _save(value);
        _lastSaved = value;
        if (_pending == null && _inFlight == 1) {
          _setStatus(AutosaveStatus.saved);
        }
      } catch (e, s) {
        // Keep the text for the next try, unless newer text replaced it.
        _pending ??= value;
        _setStatus(AutosaveStatus.failed);
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: s, library: 'autosave'),
        );
      } finally {
        _inFlight--;
      }
    });
  }

  void _setStatus(AutosaveStatus s) {
    if (!_disposed) status.value = s;
  }

  void _cancelTimers() {
    _debounce?.cancel();
    _ceiling?.cancel();
    _debounce = null;
    _ceiling = null;
  }
}
