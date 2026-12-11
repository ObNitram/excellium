import 'dart:async';
import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../editing/cell_entry.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'cell_keys.dart';
import 'edge_auto_scroll.dart';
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

/// Holds what takes the keys of a selected range (Delete, Enter, Tab, the
/// arrows): the focus of the [CellRangeSelector] on screen, for whoever
/// selects a range without the mouse. `null` without a grid.
final cellRangeKeysProvider = Provider<CellRangeKeys>((ref) => CellRangeKeys());

final class CellRangeKeys {
  FocusNode? focus;
}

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

/// The cells between two opposite corners, in display order.
typedef CellRect = ({CellAt from, CellAt to});

/// The rectangle the fill handle is being dragged over: the selection and the
/// cells it is about to fill. `null` while the handle is not dragged.
final fillPreviewProvider = NotifierProvider<FillPreview, CellRect?>(
  FillPreview.new,
);

class FillPreview extends Notifier<CellRect?> {
  @override
  CellRect? build() => null;

  void show(CellRect rect) => state = rect;

  void hide() => state = null;
}

/// The fill handle, as in a spreadsheet: the dot on the bottom right corner of
/// the selection. Dragging it down or up, right or left, fills the cells it
/// reaches with the values of the selection, or the series they start: see
/// [filledCells].
class FillHandle extends StatelessWidget {
  const FillHandle({super.key});

  /// What the pointer can grab, a little more than the dot.
  static const double extent = 11;
  static const double _dot = 9;

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: const _OnFillHandle(),
    behavior: HitTestBehavior.opaque,
    child: MouseRegion(
      cursor: SystemMouseCursors.precise,
      child: Semantics(
        label: 'Poignée de recopie',
        child: SizedBox.square(
          dimension: extent,
          child: Center(
            child: Container(
              width: _dot,
              height: _dot,
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surface, width: 1.5),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class _OnFillHandle {
  const _OnFillHandle();
}

/// Selects cells with the mouse, as in a spreadsheet: dragging from a cell
/// selects the rectangle up to the cell under the pointer, and Shift+click the
/// rectangle from the cell already selected. Dragging the [FillHandle] fills
/// the cells it reaches, then selects them along with the selection. Past an
/// edge of the rows, the grid scrolls towards the pointer.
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
  late final _keys = FocusNode(
    debugLabel: 'Plage de cellules',
    skipTraversal: true,
    onKeyEvent: _onKey,
  );

  /// The mouse pointer whose button went down on a cell or on the fill
  /// handle, until it is released.
  int? _pointer;
  GestureArenaEntry? _arenaEntry;
  CellAt? _anchor;
  CellAt? _extent;

  /// Once the pointer has reached another cell than [_anchor], or at once with
  /// Shift.
  bool _selectsRange = false;

  /// What the fill handle being dragged stretches: the selection, from its
  /// active cell.
  CellRect? _fillSource;

  /// In global coordinates.
  Offset _lastPointerPosition = Offset.zero;

  /// While a range is being selected, or the fill handle dragged: it scrolls
  /// when the pointer is past an edge of the rows, and follows the scrolling
  /// of the mouse wheel.
  Timer? _autoScroll;

  late final CellRangeKeys _rangeKeys;

  @override
  void initState() {
    super.initState();
    _rangeKeys = ref.read(cellRangeKeysProvider);
    _rangeKeys.focus = _keys;
  }

  @override
  void dispose() {
    _arenaEntry?.resolve(GestureDisposition.rejected);
    _autoScroll?.cancel();
    // The grid of the next sheet may have registered its own already.
    if (identical(_rangeKeys.focus, _keys)) _rangeKeys.focus = null;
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
    final hit = _hitTest(event.position);
    if (hit.any((target) => target is _OnFillHandle)) {
      _startFill(event);
      return;
    }
    final cell = _cellIn(hit);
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
    if (_fillSource case final source?) {
      if (event is PointerUpEvent) _fill(source);
      ref.read(fillPreviewProvider.notifier).hide();
    } else if (!_selectsRange) {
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
    _selectsRange = false;
    _fillSource = null;
  }

  /// Past an edge of the rows, the pointer stands for the cell on that edge.
  void _followPointer() {
    final cell = _cellIn(_hitTest(_withinRows(_lastPointerPosition)));
    if (cell == null) return;
    if (_fillSource case final source?) {
      _previewFill(source, cell);
    } else if (_selectsRange || cell != _anchor) {
      _extendTo(cell);
    }
  }

  void _startAutoScroll() => _autoScroll = Timer.periodic(
    gridAutoScrollPeriod,
    (_) => _scrollTowardsPointer(),
  );

  void _startFill(PointerDownEvent event) {
    final source = switch (ref.read(selectionProvider)) {
      CellSelected(:final rowId, :final columnId) => (
        from: (rowId: rowId, columnId: columnId),
        to: (rowId: rowId, columnId: columnId),
      ),
      CellRangeSelected(:final anchor, :final extent) => (
        from: anchor,
        to: extent,
      ),
      _ => null,
    };
    if (source == null) return;
    _pointer = event.pointer;
    _lastPointerPosition = event.position;
    _arenaEntry = GestureBinding.instance.gestureArena.add(event.pointer, this)
      ..resolve(GestureDisposition.accepted);
    _fillSource = source;
    ref.read(fillPreviewProvider.notifier).show(source);
    _startAutoScroll();
  }

  /// The rows and the columns the grid shows, in display order: each row
  /// once, even when it is shown in several groups.
  ({List<SheetRow> rows, List<ColumnDef> columns})? _shown() {
    final sheet = ref.read(activeSheetProvider);
    if (sheet == null) return null;
    final listed = <RowId>{};
    return (
      rows: [
        for (final row in ref.read(displayedRowsProvider(sheet.id)))
          if (listed.add(row.id)) row,
      ],
      columns: ref.read(visibleColumnsProvider(sheet.id)),
    );
  }

  /// As in a spreadsheet, the fill goes down or up, right or left: in the
  /// direction where the pointer is farthest from [source].
  void _previewFill(CellRect source, CellAt pointer) {
    final shown = _shown();
    if (shown == null) return;
    final rowIds = [for (final row in shown.rows) row.id];
    final columnIds = [for (final column in shown.columns) column.id];
    final bounds = _boundsOf(source, rowIds, columnIds);
    final row = rowIds.indexOf(pointer.rowId);
    final column = columnIds.indexOf(pointer.columnId);
    if (bounds == null || row < 0 || column < 0) return;
    final (:top, :bottom, :left, :right) = bounds;
    final rowsPast = row > bottom ? row - bottom : (row < top ? top - row : 0);
    final columnsPast = column > right
        ? column - right
        : (column < left ? left - column : 0);
    final CellRect target;
    if (rowsPast == 0 && columnsPast == 0) {
      target = source;
    } else if (rowsPast >= columnsPast) {
      target = (
        from: (rowId: rowIds[math.min(top, row)], columnId: columnIds[left]),
        to: (rowId: rowIds[math.max(bottom, row)], columnId: columnIds[right]),
      );
    } else {
      target = (
        from: (rowId: rowIds[top], columnId: columnIds[math.min(left, column)]),
        to: (
          rowId: rowIds[bottom],
          columnId: columnIds[math.max(right, column)],
        ),
      );
    }
    if (target != ref.read(fillPreviewProvider)) {
      ref.read(fillPreviewProvider.notifier).show(target);
    }
  }

  /// Indices in display order; `null` when a corner is no longer shown.
  static ({int top, int bottom, int left, int right})? _boundsOf(
    CellRect rect,
    List<RowId> rowIds,
    List<ColumnId> columnIds,
  ) {
    final rows = [
      rowIds.indexOf(rect.from.rowId),
      rowIds.indexOf(rect.to.rowId),
    ];
    final columns = [
      columnIds.indexOf(rect.from.columnId),
      columnIds.indexOf(rect.to.columnId),
    ];
    if (rows.contains(-1) || columns.contains(-1)) return null;
    return (
      top: rows.reduce(math.min),
      bottom: rows.reduce(math.max),
      left: columns.reduce(math.min),
      right: columns.reduce(math.max),
    );
  }

  /// Fills what the preview shows beyond [source], then selects it all. The
  /// active cell stays on the side of [source] the fill moved away from.
  void _fill(CellRect source) {
    final target = ref.read(fillPreviewProvider);
    final shown = _shown();
    if (target == null || target == source || shown == null) return;
    final rowIds = [for (final row in shown.rows) row.id];
    final columnIds = [for (final column in shown.columns) column.id];
    final from = _boundsOf(source, rowIds, columnIds);
    final to = _boundsOf(target, rowIds, columnIds);
    if (from == null || to == null) return;
    final sourceRows = _withInputInProgress(
      shown.rows.sublist(from.top, from.bottom + 1),
    );
    final sourceColumns = shown.columns.sublist(from.left, from.right + 1);
    final down = to.bottom > from.bottom;
    final up = to.top < from.top;
    final rightwards = to.right > from.right;
    final leftwards = to.left < from.left;
    ref
        .read(pendingSavesProvider.notifier)
        .fillCells(
          filledCells(
            rows: sourceRows,
            columns: sourceColumns,
            newRows: down
                ? shown.rows.sublist(from.bottom + 1, to.bottom + 1)
                : (up ? shown.rows.sublist(to.top, from.top) : const []),
            newColumns: rightwards
                ? shown.columns.sublist(from.right + 1, to.right + 1)
                : (leftwards
                      ? shown.columns.sublist(to.left, from.left)
                      : const []),
            before: up || leftwards,
            rowPositionsOf: (sheetId) =>
                ref.read(rowPositionsProvider(sheetId)),
          ),
        );
    final activeRow = down
        ? from.top
        : (up ? from.bottom : rowIds.indexOf(source.from.rowId));
    final activeColumn = rightwards
        ? from.left
        : (leftwards ? from.right : columnIds.indexOf(source.from.columnId));
    ref
        .read(selectionProvider.notifier)
        .selectCells(
          (rowId: rowIds[activeRow], columnId: columnIds[activeColumn]),
          (
            rowId: rowIds[activeRow == to.top ? to.bottom : to.top],
            columnId: columnIds[activeColumn == to.left ? to.right : to.left],
          ),
        );
    _keys.requestFocus();
  }

  /// What is being typed in the selected cell, and not saved yet, is filled
  /// too. It is saved when the selection moves to the filled cells.
  List<SheetRow> _withInputInProgress(List<SheetRow> rows) {
    final cell = ref.read(selectedCellProvider);
    final entry = ref.read(cellEntryProvider.notifier);
    if (cell == null || !entry.pending || !typedInCell(cell.column.type)) {
      return rows;
    }
    final input = parseCellInput(
      cell.column.type,
      entry.controller.text,
      quantityUnit: cell.column.quantityUnit,
      categories: cell.column.categories,
    );
    if (input is! CellInputOk) return rows;
    return [
      for (final row in rows)
        row.id == cell.row.id ? row.withCell(cell.column.id, input.value) : row,
    ];
  }

  void _extendTo(CellAt cell) {
    final anchor = _anchor;
    if (anchor == null || cell == _extent) return;
    _extent = cell;
    if (!_selectsRange) {
      _selectsRange = true;
      _arenaEntry?.resolve(GestureDisposition.accepted);
      // The field of the cell selected until then goes away: the keys come
      // here, for Delete.
      _keys.requestFocus();
      _startAutoScroll();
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

  /// The marks of what lies under [globalPosition], from the top.
  List<Object?> _hitTest(Offset globalPosition) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      globalPosition,
      View.of(context).viewId,
    );
    return [
      for (final entry in result.path)
        if (entry.target case RenderMetaData(:final metaData)) metaData,
    ];
  }

  static CellAt? _cellIn(List<Object?> hit) {
    for (final target in hit) {
      if (target case _CellUnderPointer(:final cell)) return cell;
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
    autoScrollTowardsEdge(
      widget.verticalScroll,
      distancePastEdge(local.dy, rows.top, rows.bottom),
    );
    autoScrollTowardsEdge(
      widget.horizontalScroll,
      distancePastEdge(local.dx, rows.left, rows.right),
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
