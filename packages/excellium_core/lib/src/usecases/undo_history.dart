import 'dart:async';

import '../ports/store.dart';

/// Before each change, [WorkbookService] asks the history to keep a snapshot of
/// the workbook ([record]). Undoing puts the last snapshot back in place, and
/// the state being left goes to the redo stack.
///
/// As-you-type input (a formula, a calc cell) saves on every character: it
/// carries a merge key, and records with the same key that are close in time
/// count as one. Undoing then erases the whole input, not a single letter.
///
/// Changes made inside a [group] count as one too, however long they take: a
/// whole request to the assistant is undone at once.
final class UndoHistory {
  UndoHistory(
    this._store, {
    this.limit = 100,
    this.mergeWindow = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final ExcelliumStore _store;
  final int limit;

  final Duration mergeWindow;
  final DateTime Function() _clock;

  final List<WorkbookSnapshot> _undo = [];
  final List<WorkbookSnapshot> _redo = [];

  /// What the last [record] cleared from the redo stack: [discardLast] puts it
  /// back, since nothing changed after all.
  List<WorkbookSnapshot> _redoClearedByLastRecord = const [];
  Object? _lastKey;
  DateTime? _lastAt;
  int _openGroupCount = 0;

  /// Whether the open group already added its snapshot. Reset by an undo or a
  /// redo: what the group changes afterwards is a new step.
  bool _openGroupHasSnapshot = false;
  final StreamController<void> _changes = StreamController.broadcast();

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Emits when [canUndo] or [canRedo] may have changed.
  Stream<void> get changes => _changes.stream;

  /// Must be called right before a change.
  ///
  /// Returns `false` if no snapshot was added because the change extends the
  /// previous one (same [mergeKey], shortly after).
  Future<bool> record({Object? mergeKey}) async {
    final inGroup = _openGroupCount > 0;
    if (inGroup && _openGroupHasSnapshot) return false;
    final now = _clock();
    // A group merges neither into the input that precedes it nor with the one
    // that follows.
    final merged =
        !inGroup &&
        mergeKey != null &&
        mergeKey == _lastKey &&
        _lastAt != null &&
        now.difference(_lastAt!) < mergeWindow &&
        _undo.isNotEmpty;
    _lastKey = inGroup ? null : mergeKey;
    _lastAt = now;
    if (merged) return false;
    if (inGroup) _openGroupHasSnapshot = true;
    _undo.add(await _store.snapshot());
    if (_undo.length > limit) _undo.removeAt(0);
    _redoClearedByLastRecord = List.of(_redo);
    _redo.clear();
    _changes.add(null);
    return true;
  }

  /// Every change recorded while [changes] runs is undone in one step. That
  /// includes the changes made elsewhere in the meantime: the user typing in a
  /// cell while the assistant works, for example.
  Future<T> group<T>(Future<T> Function() changes) async {
    _openGroupCount++;
    try {
      return await changes();
    } finally {
      _openGroupCount--;
      if (_openGroupCount == 0) _openGroupHasSnapshot = false;
    }
  }

  /// Meant for when the change finally did nothing (rejected, or in error).
  void discardLast() {
    if (_undo.isEmpty) return;
    _undo.removeLast();
    if (_redo.isEmpty) _redo.addAll(_redoClearedByLastRecord);
    _redoClearedByLastRecord = const [];
    _openGroupHasSnapshot = false;
    _lastKey = null;
    _changes.add(null);
  }

  /// Returns `false` if there is nothing to undo.
  Future<bool> undo() => _move(_undo, _redo);

  /// Returns `false` if there is nothing to redo.
  Future<bool> redo() => _move(_redo, _undo);

  Future<bool> _move(
    List<WorkbookSnapshot> from,
    List<WorkbookSnapshot> to,
  ) async {
    if (from.isEmpty) return false;
    final target = from.removeLast();
    to.add(await _store.snapshot());
    await _store.restore(target);
    // After going back, new input must not merge into the previous one.
    _lastKey = null;
    _openGroupHasSnapshot = false;
    _changes.add(null);
    return true;
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    _lastKey = null;
    _changes.add(null);
  }

  Future<void> close() => _changes.close();
}
