import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provided at startup (`main.dart`) and replaced with an in-memory store in
/// tests.
final storeProvider = Provider<ExcelliumStore>(
  (ref) => throw UnimplementedError(
    'storeProvider doit être surchargé au démarrage de l\'application.',
  ),
);

/// The only reader of the time of the machine: the application reads the time
/// here, and the tests replace it with a fixed date.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Provided at startup, like the store.
final formulaEngineProvider = Provider<FormulaEngine>(
  (ref) => throw UnimplementedError(
    'formulaEngineProvider doit être surchargé au démarrage de l\'application.',
  ),
);

final workbookServiceProvider = Provider<WorkbookService>(
  (ref) => WorkbookService(
    ref.watch(storeProvider),
    formulaEngine: ref.watch(formulaEngineProvider),
    clock: ref.watch(clockProvider),
    history: UndoHistory(
      ref.watch(storeProvider),
      clock: ref.watch(clockProvider),
    ),
  ),
);

typedef UndoState = ({bool canUndo, bool canRedo});

final undoStateProvider = StreamProvider<UndoState>((ref) async* {
  final history = ref.watch(workbookServiceProvider).history;
  UndoState read() => (canUndo: history.canUndo, canRedo: history.canRedo);
  yield read();
  await for (final _ in history.changes) {
    yield read();
  }
});

/// [UndoHistory.done] and [UndoHistory.undone].
typedef UndoEntries = ({List<HistoryEntry> done, List<HistoryEntry> undone});

final undoEntriesProvider = StreamProvider<UndoEntries>((ref) async* {
  final history = ref.watch(workbookServiceProvider).history;
  UndoEntries read() => (done: history.done, undone: history.undone);
  yield read();
  await for (final _ in history.changes) {
    yield read();
  }
});

/// Only kept for the session.
final zoomProvider = NotifierProvider<Zoom, double>(Zoom.new);

class Zoom extends Notifier<double> {
  /// As a fraction of the normal size.
  static const levels = [0.5, 0.75, 0.9, 1.0, 1.25, 1.5, 2.0];

  @override
  double build() => 1;

  void set(double level) => state = level;

  void zoomIn() {
    for (final level in levels) {
      if (level > state) {
        state = level;
        return;
      }
    }
  }

  void zoomOut() {
    for (final level in levels.reversed) {
      if (level < state) {
        state = level;
        return;
      }
    }
  }

  void reset() => state = 1;
}
