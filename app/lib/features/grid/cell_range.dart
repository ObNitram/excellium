import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../editing/cell_entry.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'cell_keys.dart';
import 'grid_providers.dart';

/// In display order, each row once even when it is shown in several groups.
typedef SelectedCellRange = ({List<SheetRow> rows, List<ColumnDef> columns});

/// The cells of the [CellRangeSelected], up to date. `null` when the selection
/// is not a range, or when one of its corners is no longer shown (a deleted or
/// filtered out row, a hidden column).
final selectedCellRangeProvider = Provider<SelectedCellRange?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null || selection is! CellRangeSelected) return null;
  final shownRows = ref.watch(displayedRowsProvider(sheet.id));
  final shownColumns = ref.watch(visibleColumnsProvider(sheet.id));
  final rowIds = selection.rowIdsAmong([
    for (final row in shownRows) row.id,
  ]).toSet();
  final columnIds = selection.columnIdsAmong([
    for (final column in shownColumns) column.id,
  ]).toSet();
  if (rowIds.isEmpty || columnIds.isEmpty) return null;
  final listedRowIds = <RowId>{};
  return (
    rows: [
      for (final row in shownRows)
        if (rowIds.contains(row.id) && listedRowIds.add(row.id)) row,
    ],
    columns: [
      for (final column in shownColumns)
        if (columnIds.contains(column.id)) column,
    ],
  );
});

/// Marks [child] as the grid cell [cell], for [CellRangeSelector] to find it
/// under the pointer.
class CellRangeTarget extends StatelessWidget {
  const CellRangeTarget({super.key, required this.cell, required this.child});

  final CellAt cell;
  final Widget child;

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: _CellUnderPointer(cell),
    behavior: HitTestBehavior.translucent,
    child: child,
  );
}

final class _CellUnderPointer {
  const _CellUnderPointer(this.cell);

  final CellAt cell;
}

/// Selects cells with the mouse, as in a spreadsheet: dragging from a cell
/// selects the rectangle up to the cell under the pointer, and Shift+click the
/// rectangle from the cell already selected. Past an edge of the rows, the
/// grid scrolls towards the pointer.
///
/// Delete or Backspace then empties every cell of the range, in one step of
/// the history. Enter, Tab and the arrows leave the range for the neighbour of
/// its active cell, the one it was started from.
///
/// A drag that starts in the text being edited in the selected cell (after a
/// click in it, or F2) selects text instead. A touch scrolls the grid.
///
/// [child] shows the column headers and, [rowsTop] below them, the rows, which
/// [horizontalScroll] and [verticalScroll] scroll.
class CellRangeSelector extends ConsumerStatefulWidget {
  const CellRangeSelector({
    super.key,
    required this.horizontalScroll,
    required this.verticalScroll,
    required this.rowsTop,
    required this.child,
  });

  final ScrollController horizontalScroll;
  final ScrollController verticalScroll;
  final double rowsTop;
  final Widget child;

  @override
  ConsumerState<CellRangeSelector> createState() => _CellRangeSelectorState();
}

/// It joins the gesture arena of the pointer, to take the press away from the
/// cell it started on once the pointer reaches another one: the cell is then
/// neither selected alone, nor its checkbox toggled. Whoever wins, the pointer
/// is followed through a [Listener]: a drag that starts by selecting the text
/// of the selected cell selects cells once it leaves it.
class _CellRangeSelectorState extends ConsumerState<CellRangeSelector>
    implements GestureArenaMember {
  static const _autoScrollPeriod = Duration(milliseconds: 16);

  /// Points scrolled at each period, at most: farther past the edge, faster.
  static const double _maxAutoScrollStep = 40;

  late final _keys = FocusNode(
    debugLabel: 'Plage de cellules',
    skipTraversal: true,
    onKeyEvent: _onKey,
  );

  /// The mouse pointer whose button went down on a cell, until it is released.
  int? _pointer;
  GestureArenaEntry? _arenaEntry;
  CellAt? _anchor;
  CellAt? _extent;

  /// In global coordinates.
  Offset _lastPointerPosition = Offset.zero;

  /// While a range is being selected: it scrolls when the pointer is past an
  /// edge of the rows, and follows the scrolling of the mouse wheel.
  Timer? _autoScroll;

  bool get _selectsRange => _autoScroll != null;

  @override
  void dispose() {
    _arenaEntry?.resolve(GestureDisposition.rejected);
    _autoScroll?.cancel();
    _keys.dispose();
    super.dispose();
  }

  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {}

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryButton ||
        _pointer != null) {
      return;
    }
    final cell = _cellAt(event.position);
    if (cell == null || _editsTextOf(cell)) return;
    _pointer = event.pointer;
    _lastPointerPosition = event.position;
    _arenaEntry = GestureBinding.instance.gestureArena.add(event.pointer, this);
    final selection = ref.read(selectionProvider);
    final selectedFrom = switch (selection) {
      CellSelected(:final rowId, :final columnId) => (
        rowId: rowId,
        columnId: columnId,
      ),
      CellRangeSelected(:final anchor) => anchor,
      _ => null,
    };
    // Shift+click in the selected cell is left to its text.
    if (HardwareKeyboard.instance.isShiftPressed &&
        selectedFrom != null &&
        selection != CellSelected(cell.rowId, cell.columnId)) {
      _anchor = selectedFrom;
      _extendTo(cell);
    } else {
      _anchor = cell;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _lastPointerPosition = event.position;
    _followPointer();
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (!_selectsRange) {
      // A click: the cell takes it.
      _arenaEntry?.resolve(GestureDisposition.rejected);
    } else if (event is PointerUpEvent) {
      if (ref.read(selectionProvider) case CellSelected(
        :final rowId,
        :final columnId,
      )) {
        // Dragged back to the cell it started from: as a click on it.
        ref
            .read(selectionProvider.notifier)
            .select(rowId, columnId, edit: true);
      }
    }
    _autoScroll?.cancel();
    _autoScroll = null;
    _pointer = null;
    _arenaEntry = null;
    _anchor = null;
    _extent = null;
  }

  /// Past an edge of the rows, the pointer stands for the cell on that edge.
  void _followPointer() {
    final cell = _cellAt(_withinRows(_lastPointerPosition));
    if (cell != null && (_selectsRange || cell != _anchor)) _extendTo(cell);
  }

  void _extendTo(CellAt cell) {
    final anchor = _anchor;
    if (anchor == null || cell == _extent) return;
    _extent = cell;
    if (!_selectsRange) {
      _arenaEntry?.resolve(GestureDisposition.accepted);
      // The field of the cell selected until then goes away: the keys come
      // here, for Delete.
      _keys.requestFocus();
      _autoScroll = Timer.periodic(
        _autoScrollPeriod,
        (_) => _scrollTowardsPointer(),
      );
    }
    ref.read(selectionProvider.notifier).selectCells(anchor, cell);
  }

  bool _editsTextOf(CellAt cell) {
    final selected = ref.read(selectedCellProvider);
    return selected != null &&
        selected.row.id == cell.rowId &&
        selected.column.id == cell.columnId &&
        typedInCell(selected.column.type) &&
        ref.read(cellEntryProvider.notifier).editingTextInCell;
  }

  CellAt? _cellAt(Offset globalPosition) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      globalPosition,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      if (entry.target case RenderMetaData(
        metaData: _CellUnderPointer(:final cell),
      )) {
        return cell;
      }
    }
    return null;
  }

  RenderBox? get _box {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  /// The local rectangle of the rows: below the column headers, as wide as the
  /// grid shows them.
  Rect _rowsIn(RenderBox box) =>
      Rect.fromLTRB(0, widget.rowsTop, box.size.width, box.size.height);

  Offset _withinRows(Offset globalPosition) {
    final box = _box;
    if (box == null) return globalPosition;
    final rows = _rowsIn(box);
    if (rows.width < 1 || rows.height < 1) return globalPosition;
    final local = box.globalToLocal(globalPosition);
    return box.localToGlobal(
      Offset(
        local.dx.clamp(rows.left, rows.right - 1),
        local.dy.clamp(rows.top, rows.bottom - 1),
      ),
    );
  }

  void _scrollTowardsPointer() {
    final box = _box;
    if (!mounted || box == null) return;
    // Laid out since the previous period: the cell under the pointer may have
    // changed with the scrolling.
    _followPointer();
    final local = box.globalToLocal(_lastPointerPosition);
    final rows = _rowsIn(box);
    _scrollBy(
      widget.verticalScroll,
      _pastEdge(local.dy, rows.top, rows.bottom),
    );
    _scrollBy(
      widget.horizontalScroll,
      _pastEdge(local.dx, rows.left, rows.right),
    );
  }

  /// Negative before [start], positive after [end].
  static double _pastEdge(double position, double start, double end) =>
      position < start
      ? position - start
      : (position > end ? position - end : 0);

  static void _scrollBy(ScrollController scroll, double pastEdge) {
    if (pastEdge == 0 || !scroll.hasClients) return;
    final position = scroll.position;
    final step =
        pastEdge.sign * (pastEdge.abs() / 3).clamp(2, _maxAutoScrollStep);
    position.jumpTo(
      (position.pixels + step).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  /// Only when the keys come to the range itself, not to a field below it.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final selection = ref.read(selectionProvider);
    final range = ref.read(selectedCellRangeProvider);
    if (!node.hasPrimaryFocus ||
        selection is! CellRangeSelected ||
        range == null) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.delete ||
            event.logicalKey == LogicalKeyboardKey.backspace)) {
      unawaited(
        ref
            .read(pendingSavesProvider.notifier)
            .clearCells(range.rows, range.columns),
      );
      return KeyEventResult.handled;
    }
    final move = cellMoveOf(event);
    if (move == null) return KeyEventResult.ignored;
    final activeRow = range.rows.firstWhere(
      (row) => row.id == selection.anchor.rowId,
    );
    final activeColumn = range.columns.firstWhere(
      (column) => column.id == selection.anchor.columnId,
    );
    final entry = ref.read(cellEntryProvider.notifier);
    if (!entry.selectNeighbour((
      row: activeRow,
      column: activeColumn,
    ), move.direction)) {
      // At the edge of the grid: the active cell alone.
      entry.selectFromKeyboard(activeRow.id, activeColumn);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _keys,
    child: Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: widget.child,
    ),
  );
}
