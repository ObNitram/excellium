import 'dart:async';

import '../ports/store.dart';
import 'recording_store.dart';

/// One step of the history: a change of the workbook, and the writes that take
/// it back.
final class HistoryEntry {
  HistoryEntry._(this.label, this.at, this._inverse, {this.revertedEntry});

  /// Says what the change did, for the user.
  final String label;

  /// When the change began.
  final DateTime at;

  /// The entry this one undid alone, through [UndoHistory.revert]; `null` for
  /// any other change.
  final HistoryEntry? revertedEntry;

  /// Undoes the change while the entry is done, redoes it once undone.
  List<InverseWrite> _inverse;

  @override
  String toString() => 'HistoryEntry($label)';
}

/// Every change of the workbook goes through [recordingStore], which keeps the
/// inverse of each write. The writes of a change make one entry: undoing it
/// applies their inverses, from the last one, and keeps the inverses of those
/// in turn, which redo it.
///
/// As-you-type input (a formula, a calc cell) saves on every character: it
/// carries a merge key, and changes with the same key that are close in time
/// make one entry. Undoing then erases the whole input, not a single letter.
///
/// Changes made inside a [group] make one entry too, however long they take:
/// a whole request to the assistant is undone at once.
///
/// Undoing, redoing and reverting wait for the changes in progress, which the
/// user made before asking: Enter saves an input without waiting, and a Ctrl+Z
/// right after it must undo that input. A change begun meanwhile waits for
/// them in turn. A group is not waited for: undoing during the assistant's
/// reply takes back what it has written so far.
final class UndoHistory implements InverseWriteJournal {
  UndoHistory(
    ExcelliumStore store, {
    this.limit = 100,
    this.mergeWindow = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _recordingStore = RecordingStore(store, this);
  }

  late final RecordingStore _recordingStore;

  /// The store to write through for the writes to be recorded.
  ExcelliumStore get recordingStore => _recordingStore;

  final int limit;

  final Duration mergeWindow;
  final DateTime Function() _clock;

  /// The oldest first.
  final List<HistoryEntry> _done = [];

  /// The next one to redo last.
  final List<HistoryEntry> _undone = [];

  /// Changes and groups in progress: the entry is recorded until the last one
  /// ends.
  int _changesInProgress = 0;
  int _groupsInProgress = 0;

  /// What the changes in progress wrote so far; `null` before their first
  /// write.
  List<InverseWrite>? _openStep;
  DateTime? _openStepAt;
  String? _openStepLabel;
  bool _openStepMergesIntoLast = false;
  Object? _openStepMergeKey;

  /// While an undo or a redo applies an entry, what it writes goes into the
  /// list this key holds in its zone, rather than into the open step: it is
  /// the way back. A zone rather than a field, so that a change made at the
  /// same time elsewhere is not taken for part of it.
  final Object _moveCaptureZoneKey = Object();

  List<InverseWrite>? get _moveCapture =>
      Zone.current[_moveCaptureZoneKey] as List<InverseWrite>?;

  /// Completes when the last change in progress ends.
  Completer<void>? _changesEnded;

  Object? _lastKey;
  DateTime? _lastAt;

  /// Undoing, redoing and reverting each wait for the previous one to end;
  /// `null` when none is in progress.
  Future<void>? _previousMove;

  final StreamController<void> _changes = StreamController.broadcast();

  bool get canUndo => _done.isNotEmpty || (_openStep?.isNotEmpty ?? false);
  bool get canRedo => _undone.isNotEmpty;

  /// The entries that [undo] can take back, the oldest first. A change still
  /// in progress is not among them yet.
  List<HistoryEntry> get done => List.unmodifiable(_done);

  /// The entries that [redo] can bring back, the next one first.
  List<HistoryEntry> get undone => List.unmodifiable(_undone.reversed);

  /// Emits when [done], [undone], [canUndo] or [canRedo] may have changed.
  Stream<void> get changes => _changes.stream;

  @override
  bool get isRecording => _moveCapture != null || _changesInProgress > 0;

  @override
  List<InverseWrite>? get keptInverses => _moveCapture ?? _openStep;

  @override
  void keep(InverseWrite inverse) {
    if (_moveCapture case final capture?) {
      capture.add(inverse);
      return;
    }
    if (_openStep == null) {
      _openStepAt = _clock();
      // Undoing becomes possible while a group is still in progress.
      if (_groupsInProgress > 0) _changes.add(null);
    }
    (_openStep ??= []).add(inverse);
  }

  /// Runs [action] as one entry named [label], or, without one, after the
  /// first change made inside it that has one. Begun while another change or
  /// a group is in progress, it is part of their entry.
  ///
  /// With [mergeKey], it joins the previous entry if that one had the same key
  /// and began less than [mergeWindow] before.
  Future<T> change<T>(
    String? label,
    Future<T> Function() action, {
    Object? mergeKey,
  }) => _inProgress(label, action, mergeKey: mergeKey, isGroup: false);

  /// Every change made while [changes] runs is undone in one step, under
  /// [label], or the label of the first change without one. That includes the
  /// changes made elsewhere in the meantime: the user typing in a cell while
  /// the assistant works, for example.
  Future<T> group<T>(Future<T> Function() changes, {String? label}) =>
      _inProgress(label, changes, isGroup: true);

  Future<T> _inProgress<T>(
    String? label,
    Future<T> Function() action, {
    Object? mergeKey,
    required bool isGroup,
  }) async {
    // Inside an undo: a repair after a revert, whose writes are part of it.
    if (_moveCapture != null) return action();
    while (_changesInProgress == 0 && _previousMove != null) {
      await _previousMove;
    }
    if (_changesInProgress == 0) {
      _changesEnded = Completer();
      final now = _clock();
      _openStepLabel = label;
      _openStepMergeKey = isGroup ? null : mergeKey;
      // A group merges neither into the input that precedes it nor with the
      // one that follows.
      _openStepMergesIntoLast =
          !isGroup &&
          mergeKey != null &&
          mergeKey == _lastKey &&
          _lastAt != null &&
          now.difference(_lastAt!) < mergeWindow &&
          _done.isNotEmpty;
      _lastAt = now;
    } else {
      _openStepLabel ??= label;
    }
    _changesInProgress++;
    if (isGroup) _groupsInProgress++;
    try {
      return await action();
    } finally {
      _changesInProgress--;
      if (isGroup) _groupsInProgress--;
      if (_changesInProgress == 0) {
        _closeOpenStep();
        _openStepLabel = null;
        _changesEnded?.complete();
        _changesEnded = null;
      }
    }
  }

  /// Turns what the changes in progress wrote so far into an entry. What they
  /// write afterwards makes another one.
  void _closeOpenStep() {
    final step = _openStep;
    final mergesIntoLast = _openStepMergesIntoLast;
    _openStep = null;
    _openStepMergesIntoLast = false;
    if (step == null || step.isEmpty) {
      _lastKey = null;
      return;
    }
    _lastKey = _openStepMergeKey;
    if (mergesIntoLast) {
      _done.last._inverse.addAll(step);
      return;
    }
    _push(
      HistoryEntry._(
        _openStepLabel ?? 'Modification',
        _openStepAt ?? _clock(),
        step,
      ),
    );
  }

  void _push(HistoryEntry entry) {
    _done.add(entry);
    if (_done.length > limit) _done.removeAt(0);
    _undone.clear();
    _changes.add(null);
  }

  /// Returns `false` if there is nothing to undo, or if the store refused the
  /// undo (a shared workbook): the entry is then still to undo.
  Future<bool> undo() => _oneAtATime(() => _move(_done, _undone));

  /// Returns `false` if there is nothing to redo, or if the store refused the
  /// redo.
  Future<bool> redo() => _oneAtATime(() => _move(_undone, _done));

  /// Undoes or redoes entries until the workbook is as it was right after
  /// [entry]; `null` takes it back to before the oldest entry.
  Future<void> goTo(HistoryEntry? entry) async {
    if (entry == null) {
      while (await undo()) {}
    } else if (_undone.contains(entry)) {
      while (!_done.contains(entry) && await redo()) {}
    } else {
      while (_done.contains(entry) && _done.last != entry && await undo()) {}
    }
  }

  /// Undoes [entry] alone: the changes made after it stay, except where they
  /// changed the same thing, which gets back its value from before [entry].
  /// Recorded as a new entry, which undoing takes back.
  ///
  /// [repair], run right after, puts right what that breaks in the rules of the
  /// workbook; its writes are part of the new entry. Does nothing if [entry]
  /// is not done.
  Future<void> revert(HistoryEntry entry, {Future<void> Function()? repair}) =>
      _oneAtATime(() async {
        _closeOpenStep();
        if (!_done.contains(entry)) return;
        final (:inverse, :written) = await _applied(
          entry._inverse,
          laterChangesKept: true,
          andThen: repair,
        );
        _lastKey = null;
        if (!written || inverse.isEmpty) return;
        _push(
          HistoryEntry._(
            'Annulation : ${entry.label}',
            _clock(),
            inverse,
            revertedEntry: entry,
          ),
        );
      });

  Future<T> _oneAtATime<T>(Future<T> Function() move) {
    Future<T> afterTheChangesInProgress() async {
      while (_changesInProgress > 0 && _groupsInProgress == 0) {
        await _changesEnded!.future;
      }
      return move();
    }

    final previous = _previousMove;
    final result = previous == null
        ? afterTheChangesInProgress()
        : previous.then((_) => afterTheChangesInProgress());
    late final Future<void> settled;
    settled = result.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_previousMove, settled)) _previousMove = null;
    });
    _previousMove = settled;
    return result;
  }

  Future<bool> _move(List<HistoryEntry> from, List<HistoryEntry> to) async {
    _closeOpenStep();
    if (from.isEmpty) return false;
    final entry = from.removeLast();
    final ({List<InverseWrite> inverse, bool written}) applied;
    try {
      applied = await _applied(entry._inverse, laterChangesKept: false);
    } catch (_) {
      from.add(entry);
      rethrow;
    }
    if (!applied.written) {
      from.add(entry);
      return false;
    }
    entry._inverse = applied.inverse;
    to.add(entry);
    _lastKey = null;
    _changes.add(null);
    return true;
  }

  /// Applies [inverse], from the last write, in one transaction, and returns
  /// the inverses of what that wrote, unless the store refused it.
  Future<({List<InverseWrite> inverse, bool written})> _applied(
    List<InverseWrite> inverse, {
    required bool laterChangesKept,
    Future<void> Function()? andThen,
  }) async {
    final capture = <InverseWrite>[];
    final (result: _, :written) = await runZoned(
      () => _recordingStore.transactionWithOutcome(() async {
        for (final write in inverse.reversed) {
          await write(_recordingStore, laterChangesKept: laterChangesKept);
        }
        if (andThen != null) await andThen();
      }),
      zoneValues: {_moveCaptureZoneKey: capture},
    );
    return (inverse: capture, written: written);
  }

  void clear() {
    _done.clear();
    _undone.clear();
    _lastKey = null;
    _changes.add(null);
  }

  Future<void> close() => _changes.close();
}
