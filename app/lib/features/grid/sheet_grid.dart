import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/confirm.dart';
import '../../shared/drag_data.dart';
import '../../shared/french_lists.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../collaboration/collaboration.dart';
import '../columns/column_header.dart';
import '../views/view_providers.dart';
import 'calc_pane.dart';
import 'cell_range.dart';
import 'cell_view.dart';
import 'columns_in_view.dart';
import 'edge_auto_scroll.dart';
import 'grid_providers.dart';
import 'grid_shimmer.dart';
import 'grid_scrollbar.dart';
import 'group_rows.dart';
import 'header_click.dart';
import 'sliver_varied_extent_list_with_item_ends.dart';

/// Column headers, row numbers, cells, and below the table the calc pane.
///
/// Only displays the columns and rows kept by the current view. If the view
/// groups the rows, the table alternates group headers, rows of the group and
/// "Ajouter une ligne" footers.
class SheetGrid extends ConsumerStatefulWidget {
  const SheetGrid({super.key, required this.sheet});

  final Sheet sheet;

  @override
  ConsumerState<SheetGrid> createState() => _SheetGridState();
}

/// What the grid draws of the selection of another participant of a shared
/// workbook: a line around the cells, and the cell they stand on.
typedef _RemoteSelection = ({
  Color color,
  String name,
  Set<RowId> rowIds,
  Set<ColumnId> columnIds,
  SharedCellAt? cursor,
});

_RemoteSelection? _remoteSelectionOf(
  Participant participant,
  List<RowId> shownRowIds,
  List<ColumnId> shownColumnIds,
) {
  final (
    Set<RowId> rowIds,
    Set<ColumnId> columnIds,
    SharedCellAt? cursor,
  ) = switch (participant.selection) {
    null => (const <RowId>{}, const <ColumnId>{}, null),
    SharedCell(:final rowId, :final columnId) => (
      {rowId},
      {columnId},
      (rowId: rowId, columnId: columnId),
    ),
    SharedCellRange(:final anchor, :final extent) => (
      shownFromTo(shownRowIds, anchor.rowId, extent.rowId).toSet(),
      shownFromTo(shownColumnIds, anchor.columnId, extent.columnId).toSet(),
      anchor,
    ),
    SharedRows(:final rowIds) => (rowIds, shownColumnIds.toSet(), null),
    SharedColumns(:final columnIds) => (shownRowIds.toSet(), columnIds, null),
  };
  if (rowIds.isEmpty || columnIds.isEmpty) return null;
  return (
    color: colorOf(participant),
    name: displayedNameOf(participant),
    rowIds: rowIds,
    columnIds: columnIds,
    cursor: cursor,
  );
}

sealed class _TableListItem {
  const _TableListItem();
}

final class _RowItem extends _TableListItem {
  const _RowItem(this.row, [this.group]);

  final SheetRow row;

  /// A row of several groups (multiple categories) is shown in each.
  final RowGroup? group;
}

final class _GroupItem extends _TableListItem {
  const _GroupItem(this.group, {required this.first});

  final RowGroup group;
  final bool first;
}

final class _GroupAddItem extends _TableListItem {
  const _GroupAddItem(this.group);

  final RowGroup group;
}

/// The key of an item of the table, which also tells where the item was built:
/// that is nearly always where the next build has it.
final class _TableListItemKey extends LocalKey {
  const _TableListItemKey(this.id, {required this.builtAtIndex});

  final Object id;

  /// Not part of what makes two keys the same.
  final int builtAtIndex;

  @override
  bool operator ==(Object other) =>
      other is _TableListItemKey && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The button that adds a row, or a message.
class _SheetGridState extends ConsumerState<SheetGrid> {
  // The table and the calc cells scroll together horizontally, so that each
  // calc cell stays below its column.
  final _gridScroll = PixelScrollController();
  final _rowsScroll = PixelScrollController();
  late final PixelScrollController _calcScroll = PixelScrollController(
    // When the pane reappears, it realigns on the table.
    onAttach: (_) => WidgetsBinding.instance.addPostFrameCallback(
      (_) => _follow(_gridScroll, _calcScroll),
    ),
  );
  bool _syncing = false;

  /// From the left of the table, where each column shown starts, then where
  /// the last one ends, as the last build laid them out.
  List<double> _columnEdges = const [0];

  /// As the last layout of the table gave it.
  double _tableViewWidth = double.infinity;

  /// Those the rows and the group headers were last built with.
  ColumnsInView? _columnsInViewOfRows;

  /// Builds the rows and the group headers again, without the rest of the
  /// grid, when other columns come into view.
  final _otherColumnsInView = _Signal();

  @override
  void initState() {
    super.initState();
    _gridScroll.addListener(() => _follow(_gridScroll, _calcScroll));
    _calcScroll.addListener(() => _follow(_calcScroll, _gridScroll));
    _gridScroll.addListener(_rebuildRowsWhenOtherColumnsComeIntoView);
  }

  @override
  void dispose() {
    _gridScroll.dispose();
    _rowsScroll.dispose();
    _calcScroll.dispose();
    _otherColumnsInView.dispose();
    super.dispose();
  }

  ColumnsInView _columnsInView() => ColumnsInView.among(
    _columnEdges,
    scrollOffset: _gridScroll.hasClients ? _gridScroll.offset : 0,
    viewportWidth: _tableViewWidth,
  );

  /// For a row or a group header being built.
  ColumnsInView _columnsInViewForRows() =>
      _columnsInViewOfRows = _columnsInView();

  void _rebuildRowsWhenOtherColumnsComeIntoView() {
    if (_columnsInView() != _columnsInViewOfRows) _otherColumnsInView.send();
  }

  /// Scrolls [scroll] just enough for what lies [start] after the beginning of
  /// its content, and is [extent] long, to be in view.
  static void _bringIntoView(
    ScrollController scroll,
    double start,
    double extent,
  ) {
    if (!scroll.hasClients) return;
    final position = scroll.position;
    final end = start + extent;
    final double target;
    if (start < position.pixels) {
      target = start;
    } else if (end > position.pixels + position.viewportDimension) {
      target = end - position.viewportDimension;
    } else {
      return;
    }
    position.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  void _follow(ScrollController from, ScrollController to) {
    if (_syncing || !from.hasClients || !to.hasClients) return;
    final offset = from.offset.clamp(0.0, to.position.maxScrollExtent);
    if ((to.offset - offset).abs() < precisionErrorTolerance) return;
    _syncing = true;
    to.jumpTo(offset);
    _syncing = false;
  }

  @override
  Widget build(BuildContext context) {
    final sheet = widget.sheet;
    final allColumns = ref.watch(columnsProvider(sheet.id)).value;
    final allRows = ref.watch(rowsProvider(sheet.id)).value;
    if (allColumns == null || allRows == null) {
      return const GridShimmer();
    }
    final columns = ref.watch(visibleColumnsProvider(sheet.id));
    final rows = ref.watch(visibleRowsProvider(sheet.id));
    final sortColumnId = ref.watch(
      viewSpecProvider(sheet.id).select((spec) => spec.query.sort?.columnId),
    );
    final sortColumn = allColumns
        .where((column) => column.id == sortColumnId)
        .firstOrNull;
    final selection = ref.watch(selectionProvider);
    final columnPreview = ref.watch(columnResizeProvider);
    final rowPreview = ref.watch(rowResizeProvider);
    final filtered = ref.watch(
      viewSpecProvider(sheet.id)
          .select((s) => s.query.activeFilters.isNotEmpty),
    );
    final groupColumn = ref.watch(groupColumnProvider(sheet.id));
    final groups = ref.watch(rowGroupsProvider(sheet.id));
    final collapsed = ref.watch(collapsedGroupsProvider);
    final pane = ref.watch(calcPaneProvider);
    final cellSources = CellSources.watch(ref, sheet.id, columns);
    // Watched here rather than by each row number, for the same reason as
    // the cell sources.
    final rowsMovedByDrag = ref.watch(rowsMovedByDragProvider);

    // Everything the table contains is a whole number of pixels, so that its
    // lines stay sharp (see pixel_lines.dart).
    final scale = PixelScale.of(context);
    _gridScroll.scale = scale;
    _rowsScroll.scale = scale;
    _calcScroll.scale = scale;
    double snap(double points) => PixelScale.snapTo(scale, points);

    double widthOf(ColumnDef column) => snap(
      columnPreview?.id == column.id.value ? columnPreview!.size : column.width,
    );
    double heightOf(SheetRow row) => snap(
      rowPreview?.id == row.id.value
          ? rowPreview!.size
          : (row.height ?? SheetRow.defaultHeight),
    );

    var columnEdge = snap(AppSizes.rowHeaderWidth);
    _columnEdges = [
      columnEdge,
      for (final column in columns) columnEdge += widthOf(column),
    ];
    final width = _columnEdges.last + snap(_AddButton.size);

    final grouped = groupColumn != null && groups != null;
    final items = <_TableListItem>[
      if (grouped)
        for (final (index, group) in groups.indexed) ...[
          _GroupItem(group, first: index == 0),
          if (!collapsed.contains(
            CollapsedGroups.idOf(groupColumn, group),
          )) ...[
            for (final row in group.rows) _RowItem(row, group),
            if (!group.hasNoValue) _GroupAddItem(group),
          ],
        ]
      else
        for (final row in rows) _RowItem(row),
    ];

    final wholeRowIds = selection?.wholeRowIds ?? const <RowId>{};
    final wholeColumnIds = selection?.wholeColumnIds ?? const <ColumnId>{};
    final shownRowIds = [
      for (final item in items)
        if (item case _RowItem(:final row)) row.id,
    ];
    final shownColumnIds = [for (final column in columns) column.id];
    final selectedRowIdsByGroupKey = <String?, Set<RowId>>{};
    for (final item in items) {
      if (item case _RowItem(:final row, :final group)
          when wholeRowIds.contains(row.id)) {
        (selectedRowIdsByGroupKey[group?.key] ??= {}).add(row.id);
      }
    }
    bool isWholeRowSelectedAt(int index) =>
        index >= 0 &&
        index < items.length &&
        switch (items[index]) {
          _RowItem(:final row) => wholeRowIds.contains(row.id),
          _ => false,
        };
    bool isWholeColumnSelectedAt(int index) =>
        index >= 0 &&
        index < columns.length &&
        wholeColumnIds.contains(columns[index].id);
    final rangeRowIds = selection is CellRangeSelected
        ? selection.rowIdsAmong(shownRowIds).toSet()
        : const <RowId>{};
    final rangeColumnIds = selection is CellRangeSelected
        ? selection.columnIdsAmong(shownColumnIds).toSet()
        : const <ColumnId>{};
    bool isRowOfRangeAt(int index) =>
        index >= 0 &&
        index < items.length &&
        switch (items[index]) {
          _RowItem(:final row) => rangeRowIds.contains(row.id),
          _ => false,
        };
    bool isColumnOfRangeAt(int index) =>
        index >= 0 &&
        index < columns.length &&
        rangeColumnIds.contains(columns[index].id);
    final fillPreview = ref.watch(fillPreviewProvider);
    final fillRowIds = fillPreview == null
        ? const <RowId>{}
        : shownFromTo(
            shownRowIds,
            fillPreview.from.rowId,
            fillPreview.to.rowId,
          ).toSet();
    final fillColumnIds = fillPreview == null
        ? const <ColumnId>{}
        : shownFromTo(
            shownColumnIds,
            fillPreview.from.columnId,
            fillPreview.to.columnId,
          ).toSet();
    final remoteSelections = [
      for (final participant in ref.watch(othersInSheetProvider(sheet.id)))
        ?_remoteSelectionOf(participant, shownRowIds, shownColumnIds),
    ];

    /// The lines around the rectangle of [rowIds] × [columnIds] that the cell
    /// at [itemIndex] in [columnIndex] draws, in [line]. A cell draws its
    /// right and bottom grid lines: those that separate the rectangle from the
    /// rest are drawn in [line]. Above its first row lies a column header or a
    /// group header, which a cell does not draw: the first row draws that line
    /// inside, and so does the first column on its left, unless
    /// [headersFrameIt], as for a range, whose headers are highlighted.
    Edges? linesAround(
      Set<RowId> rowIds,
      Set<ColumnId> columnIds,
      Line line,
      int itemIndex,
      int columnIndex, {
      bool headersFrameIt = false,
    }) {
      if (rowIds.isEmpty || columnIds.isEmpty) return null;
      bool inside(int item, int column) =>
          item >= 0 &&
          item < items.length &&
          column >= 0 &&
          column < columns.length &&
          columnIds.contains(columns[column].id) &&
          switch (items[item]) {
            _RowItem(:final row) => rowIds.contains(row.id),
            _ => false,
          };
      final isInside = inside(itemIndex, columnIndex);
      final right = isInside != inside(itemIndex, columnIndex + 1);
      final bottom = isInside != inside(itemIndex + 1, columnIndex);
      final top =
          isInside &&
          (itemIndex == 0
              ? !headersFrameIt
              : items[itemIndex - 1] is! _RowItem);
      final left = isInside && columnIndex == 0 && !headersFrameIt;
      if (!top && !right && !bottom && !left) return null;
      return Edges(
        top: top ? line : null,
        right: right ? line : null,
        bottom: bottom ? line : null,
        left: left ? line : null,
      );
    }

    /// Where the fill handle lies: the bottom right cell of the selection.
    /// `null` without one, or when its cells are all computed by formulas.
    ({int itemIndex, int columnIndex})? fillHandleCell() {
      final (rowIds, columnIds) = switch (selection) {
        CellSelected(:final rowId, :final columnId) => ({rowId}, {columnId}),
        CellRangeSelected() => (rangeRowIds, rangeColumnIds),
        _ => (const <RowId>{}, const <ColumnId>{}),
      };
      final itemIndex = items.lastIndexWhere(
        (item) => switch (item) {
          _RowItem(:final row) => rowIds.contains(row.id),
          _ => false,
        },
      );
      final columnIndex = columns.lastIndexWhere(
        (column) => columnIds.contains(column.id),
      );
      final fillsSomething = columns.any(
        (column) =>
            columnIds.contains(column.id) && column.type != ColumnType.formula,
      );
      if (itemIndex < 0 || columnIndex < 0 || !fillsSomething) return null;
      return (itemIndex: itemIndex, columnIndex: columnIndex);
    }

    final fillHandleAt = fillHandleCell();

    // A row keeps its element, and the field being typed in keeps its focus,
    // when the save moves the row (a sorted column, a filter).
    Object idOf(_TableListItem item) => switch (item) {
      _RowItem(:final row, :final group) => (group?.key, row.id),
      _GroupItem(:final group) => ('group', group.key),
      _GroupAddItem(:final group) => ('add', group.key),
    };
    // Only built when an item is no longer where it was: on a large sheet,
    // it costs more than the rest of this build.
    late final indexOfId = {
      for (final (index, item) in items.indexed) idOf(item): index,
    };
    int? indexOfKey(Key key) {
      if (key is! _TableListItemKey) return null;
      final index = key.builtAtIndex;
      return index < items.length && idOf(items[index]) == key.id
          ? index
          : indexOfId[key.id];
    }

    double extentOf(_TableListItem item) => switch (item) {
      _RowItem(:final row) => heightOf(row),
      _GroupItem(:final first) =>
        (first ? 0 : snap(GroupHeader.gap)) + snap(GroupHeader.height),
      _GroupAddItem() => snap(GroupAddRow.height),
    };

    var itemEnd = 0.0;
    final itemEnds = [for (final item in items) itemEnd += extentOf(item)];

    /// Where the fill handle is centred: on the grid lines of the corner, which
    /// the cells draw on their last pixel.
    double rightOfColumn(int columnIndex) =>
        snap(AppSizes.rowHeaderWidth) +
        columns
            .take(columnIndex + 1)
            .fold(0.0, (right, column) => right + widthOf(column)) -
        0.5 / scale;
    double bottomOfItem(int itemIndex) => itemEnds[itemIndex] - 0.5 / scale;

    /// The row numbers scroll with the table: the first column brings them
    /// back into view with it.
    void bringColumnIntoView(ColumnId columnId) {
      var left = snap(AppSizes.rowHeaderWidth);
      for (final column in columns) {
        if (column.id == columnId) {
          final start = column == columns.first ? 0.0 : left;
          _bringIntoView(_gridScroll, start, left + widthOf(column) - start);
          return;
        }
        left += widthOf(column);
      }
    }

    if (ref.watch(rowToRevealProvider) case (:final rowId, :final columnId)?) {
      var top = 0.0;
      double? height;
      for (final item in items) {
        if (item case _RowItem(:final row) when row.id == rowId) {
          height = heightOf(row);
          break;
        }
        top += extentOf(item);
      }
      // The row of a folded group is not among the items: its group is
      // unfolded first, and the row is brought into view at the next build.
      final foldedGroupThatHoldsIt = height != null || !grouped
          ? null
          : groups
                .where(
                  (group) =>
                      collapsed.contains(
                        CollapsedGroups.idOf(groupColumn, group),
                      ) &&
                      group.rows.any((row) => row.id == rowId),
                )
                .firstOrNull;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (foldedGroupThatHoldsIt != null) {
          ref
              .read(collapsedGroupsProvider.notifier)
              .unfold(groupColumn!, foldedGroupThatHoldsIt);
          return;
        }
        ref.read(rowToRevealProvider.notifier).done();
        final rowHeight = height;
        if (rowHeight == null) return;
        _bringIntoView(_rowsScroll, top, rowHeight);
        if (columnId != null) bringColumnIntoView(columnId);
      });
    }

    Widget tail() {
      String? notice;
      if (filtered) {
        notice = rows.isEmpty
            ? 'Aucune ligne ne correspond aux filtres.'
            : 'Des lignes sont masquées par les filtres.';
      } else if (grouped && groups.isEmpty) {
        notice = 'Aucune ligne à regrouper.';
      }
      if (notice != null) {
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            notice,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        );
      }
      // In a grouped view, a row is added from its group: an empty row would
      // belong to none.
      if (grouped) return const SizedBox(height: 12);
      return Align(
        alignment: Alignment.centerLeft,
        child: _AddButton(
          tooltip: 'Ajouter une ligne',
          width: AppSizes.rowHeaderWidth,
          onPressed: () => ref.read(workbookServiceProvider).addRow(sheet.id),
        ),
      );
    }

    Widget buildItemContent(int index) {
      final item = items[index];
      switch (item) {
        case _GroupItem(:final group, :final first):
          return ListenableBuilder(
            listenable: _otherColumnsInView,
            builder: (context, _) => Align(
              alignment: Alignment.centerLeft,
              child: GroupHeader(
                column: groupColumn!,
                group: group,
                columns: columns,
                columnsInView: _columnsInViewForRows(),
                widthOf: widthOf,
                first: first,
              ),
            ),
          );

        case _GroupAddItem(:final group):
          return Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: width - snap(_AddButton.size),
              child: GroupAddRow(
                sheet: sheet,
                column: groupColumn!,
                group: group,
                firstColumn: columns.isEmpty ? null : columns.first,
              ),
            ),
          );

        case _RowItem(:final row, :final group):
          final height = heightOf(row);
          final rowSelected = wholeRowIds.contains(row.id);
          final rowInRange = isRowOfRangeAt(index);
          // The selected cell holds the keyboard focus: it stays built out of
          // view.
          final selectedColumnId =
              selection is CellSelected && selection.rowId == row.id
              ? selection.columnId
              : null;
          final rowNumber = _RowNumber(
            row: row,
            height: height,
            sortColumn: sortColumn,
            groupKey: group?.key,
            draggedRowIds: rowSelected
                ? selectedRowIdsByGroupKey[group?.key]!
                : {row.id},
            movedByDrag: rowsMovedByDrag.contains(row.id),
            active:
                rowInRange ||
                (selection is CellSelected && selection.rowId == row.id),
            selected: rowSelected,
            selectionJoinsRowAbove:
                rowSelected && isWholeRowSelectedAt(index - 1),
            selectionJoinsRowBelow:
                rowSelected && isWholeRowSelectedAt(index + 1),
            shownRowIds: shownRowIds,
          );
          return ListenableBuilder(
            listenable: _otherColumnsInView,
            builder: (context, _) {
              final inView = _columnsInViewForRows();
              return Row(
                children: [
                  rowNumber,
                  ...cellsInView(
                    columns: columns,
                    builds: (columnIndex, column) =>
                        inView.contains(columnIndex) ||
                        column.id == selectedColumnId,
                    widthOf: widthOf,
                    cellOf: (columnIndex, column) => CellView(
                      key: ValueKey(column.id),
                      row: row,
                      column: column,
                      width: widthOf(column),
                      height: height,
                      selected:
                          selection is CellSelected &&
                          selection.rowId == row.id &&
                          selection.columnId == column.id,
                      inSelectedColumnOrRow:
                          rowSelected || wholeColumnIds.contains(column.id),
                      inSelectedRange:
                          rowInRange && isColumnOfRangeAt(columnIndex),
                      activeInRange:
                          selection is CellRangeSelected &&
                          selection.anchor ==
                              (rowId: row.id, columnId: column.id),
                      fillPreviewLines: linesAround(
                        fillRowIds,
                        fillColumnIds,
                        const Line(AppColors.textMuted),
                        index,
                        columnIndex,
                      ),
                      rangeLines: linesAround(
                        rangeRowIds,
                        rangeColumnIds,
                        const Line(AppColors.accent),
                        index,
                        columnIndex,
                        headersFrameIt: true,
                      ),
                      remoteSelectionLines: remoteSelections.isEmpty
                          ? const []
                          : [
                              for (final remote in remoteSelections)
                                ?linesAround(
                                  remote.rowIds,
                                  remote.columnIds,
                                  Line(remote.color),
                                  index,
                                  columnIndex,
                                ),
                            ],
                      remoteCursor: switch (remoteSelections
                          .where(
                            (remote) =>
                                remote.cursor ==
                                (rowId: row.id, columnId: column.id),
                          )
                          .firstOrNull) {
                        null => null,
                        final remote => (
                          color: remote.color,
                          name: remote.name,
                          nameAbove: index > 0,
                        ),
                      },
                      sources: cellSources,
                    ),
                  ),
                ],
              );
            },
          );
      }
    }

    Widget buildItem(int index) => KeyedSubtree(
      key: _TableListItemKey(idOf(items[index]), builtAtIndex: index),
      child: buildItemContent(index),
    );

    // The horizontal bar runs below the calc cells too: they scroll with the
    // table.
    return GridScrollbar(
      axis: Axis.horizontal,
      controller: _gridScroll,
      // The corner below the vertical bars: the track is as wide as what it
      // scrolls.
      afterTrack: SizedBox(width: snap(GridScrollbar.thickness)),
      child: Column(
        children: [
          Expanded(
            child: GridScrollbar(
              axis: Axis.vertical,
              controller: _rowsScroll,
              // The rows scroll below the column headers.
              beforeTrack: const LinedBox(
                height: AppSizes.rowHeight,
                edges: [Edges(bottom: Line(AppColors.headerLine))],
              ),
              child: GridDragAutoScroll(
                horizontalScroll: _gridScroll,
                verticalScroll: _rowsScroll,
                rowsTop: snap(AppSizes.rowHeight),
                child: CellRangeSelector(
                  horizontalScroll: _gridScroll,
                  verticalScroll: _rowsScroll,
                  rowsTop: snap(AppSizes.rowHeight),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      _tableViewWidth = constraints.maxWidth;
                      return NotificationListener<ScrollMetricsNotification>(
                        // Laying out the table may move its scrolling without
                        // notifying, when it narrows or its view widens.
                        onNotification: (notification) {
                          if (notification.depth == 0) {
                            _rebuildRowsWhenOtherColumnsComeIntoView();
                          }
                          return false;
                        },
                        child: SingleChildScrollView(
                          controller: _gridScroll,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: width < constraints.maxWidth
                                ? constraints.maxWidth
                                : width,
                            height: constraints.maxHeight,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const _Corner(),
                                    for (final (index, column)
                                        in columns.indexed)
                                      ColumnHeader(
                                        key: ValueKey(column.id),
                                        column: column,
                                        width: widthOf(column),
                                        allColumns: allColumns,
                                        shownColumnIds: shownColumnIds,
                                        selectionJoinsColumnOnLeft:
                                            isWholeColumnSelectedAt(index) &&
                                            isWholeColumnSelectedAt(index - 1),
                                        selectionJoinsColumnOnRight:
                                            isWholeColumnSelectedAt(index) &&
                                            isWholeColumnSelectedAt(index + 1),
                                      ),
                                    _AddButton(
                                      tooltip: 'Ajouter une colonne',
                                      onPressed: () => ref
                                          .read(workbookServiceProvider)
                                          .addColumn(sheet.id),
                                    ),
                                  ],
                                ),
                                Expanded(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    // The fill handle stays within the rows.
                                    clipBehavior: Clip.hardEdge,
                                    children: [
                                      CustomScrollView(
                                        controller: _rowsScroll,
                                        scrollBehavior:
                                            GridScrollbar.withoutAutomaticScrollbar(
                                              context,
                                            ),
                                        semanticChildCount: items.length,
                                        slivers: [
                                          // Given the height of each item, the list jumps
                                          // straight to any offset: without them, it lays
                                          // out every row in between to find where it
                                          // lands, which froze a dragged scrollbar.
                                          SliverVariedExtentListWithItemEnds.builder(
                                            itemCount: items.length,
                                            itemExtentBuilder: (index, _) =>
                                                extentOf(items[index]),
                                            itemEnds: itemEnds,
                                            findChildIndexCallback: indexOfKey,
                                            itemBuilder: (context, index) =>
                                                buildItem(index),
                                          ),
                                          // The end of the scrolling falls on a whole
                                          // pixel too.
                                          SliverToBoxAdapter(
                                            child: PixelHeight(child: tail()),
                                          ),
                                        ],
                                      ),
                                      if (fillHandleAt case (
                                        :final itemIndex,
                                        :final columnIndex,
                                      ))
                                        ListenableBuilder(
                                          listenable: _rowsScroll,
                                          builder: (context, _) => Positioned(
                                            left:
                                                rightOfColumn(columnIndex) -
                                                FillHandle.extent / 2,
                                            top:
                                                bottomOfItem(itemIndex) -
                                                (_rowsScroll.hasClients
                                                    ? _rowsScroll.offset
                                                    : 0) -
                                                FillHandle.extent / 2,
                                            child: const FillHandle(),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          const CalcPaneBar(),
          if (!pane.hidden)
            SizedBox(
              height: snap(pane.height),
              child: CalcGrid(
                sheet: sheet,
                columns: columns,
                widthOf: widthOf,
                contentWidth: width,
                horizontal: _calcScroll,
              ),
            ),
        ],
      ),
    );
  }
}

class _Corner extends StatelessWidget {
  const _Corner();

  @override
  Widget build(BuildContext context) {
    return const LinedBox(
      width: AppSizes.rowHeaderWidth,
      height: AppSizes.rowHeight,
      color: AppColors.header,
      edges: [headerEdges],
    );
  }
}

/// As for a column header:
/// - click: selects the whole row; Ctrl+click adds it to the selected rows or
///   takes it out, Shift+click selects the rows up to it;
/// - right click: opens the menu of the row, or of the selected rows if it is
///   one of them;
/// - bottom edge: sets the row height (double-click: default height);
/// - drag: moves the row, which takes the place of the one it is dropped on,
///   along with the other selected rows of its group when it is selected; in
///   a sorted view, a message says why it does not move.
class _RowNumber extends ConsumerStatefulWidget {
  const _RowNumber({
    required this.row,
    required this.height,
    required this.sortColumn,
    required this.groupKey,
    required this.draggedRowIds,
    required this.movedByDrag,
    required this.active,
    required this.selected,
    required this.selectionJoinsRowAbove,
    required this.selectionJoinsRowBelow,
    required this.shownRowIds,
  });

  final SheetRow row;
  final double height;

  /// The column the view sorts the rows by: the order of the rows is then
  /// that of the sort, and they do not move.
  final ColumnDef? sortColumn;

  /// That of the group the row is shown in; `null` without groups. A row only
  /// moves within its group: elsewhere, its value would bring it back to its
  /// own.
  final String? groupKey;

  /// What a drag of the number moves: the selected rows shown in the group of
  /// the row when it is one of them, otherwise the row alone.
  final Set<RowId> draggedRowIds;

  /// The row is among those a drag moves: it shows faded until the drop.
  final bool movedByDrag;

  /// A cell of the row is selected.
  final bool active;

  /// The whole row is selected.
  final bool selected;

  /// The row shown right above or below is selected too: the two share the
  /// frame of the selection.
  final bool selectionJoinsRowAbove;
  final bool selectionJoinsRowBelow;

  /// In display order, for Shift+click.
  final List<RowId> shownRowIds;

  @override
  ConsumerState<_RowNumber> createState() => _RowNumberState();
}

class _RowNumberState extends ConsumerState<_RowNumber> {
  double? _dragHeight;
  final _menu = PopoverController();

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final selected = widget.selected;
    final row = widget.row;
    final number = row.position + 1;
    Widget selectableNumber = Semantics(
      button: true,
      selected: selected,
      label: 'Sélectionner la ligne $number',
      // On the background of the row number, in every row: see
      // InklessTapArea.
      child: InklessTapArea(
        onTap: () => ref
            .read(selectionProvider.notifier)
            .clickRowNumber(
              row.id,
              HeaderClick.fromKeyboard(),
              shownRowIds: widget.shownRowIds,
            ),
        onSecondaryTap: _menu.toggle,
        hoverColor: AppColors.hoverOnTint,
        child: Center(
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: 12,
              fontWeight: active || selected
                  ? FontWeight.w600
                  : FontWeight.w500,
              color: active ? AppColors.accent : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
    final sortColumn = widget.sortColumn;
    if (sortColumn != null) {
      selectableNumber = GestureDetector(
        onVerticalDragStart: (_) => _explainWhySortedRowsDoNotMove(sortColumn),
        child: selectableNumber,
      );
    } else {
      final rowsMovedByDrag = ref.read(rowsMovedByDragProvider.notifier);
      selectableNumber = Draggable<GridRowDrag>(
        data: GridRowDrag(
          row.id,
          position: row.position,
          groupKey: widget.groupKey,
          movedIds: widget.draggedRowIds,
        ),
        axis: Axis.vertical,
        dragAnchorStrategy: _besideTheRowNumbers,
        onDragStarted: () {
          rowsMovedByDrag.start(widget.draggedRowIds);
          GridDragAutoScroll.follow(context, Axis.vertical);
        },
        // Unlike onDragEnd, called even once the grabbed row has scrolled out
        // of the grid.
        onDragCompleted: rowsMovedByDrag.end,
        onDraggableCanceled: (_, _) => rowsMovedByDrag.end(),
        feedback: HeaderDragFeedback(
          label: widget.draggedRowIds.length == 1
              ? 'Ligne $number'
              : '${widget.draggedRowIds.length} lignes',
        ),
        child: widget.movedByDrag
            ? const Opacity(opacity: 0.4, child: SizedBox.expand())
            : selectableNumber,
      );
    }
    return DragTarget<GridRowDrag>(
      onWillAcceptWithDetails: (details) =>
          widget.sortColumn == null &&
          !details.data.movedIds.contains(row.id) &&
          details.data.groupKey == widget.groupKey,
      onAcceptWithDetails: (details) => ref
          .read(workbookServiceProvider)
          .moveRows(
            row.sheetId,
            details.data.movedIds,
            grabbed: details.data.id,
            target: row.id,
          ),
      builder: (context, candidates, _) {
        final dropping = candidates.isNotEmpty;
        // The drop marker is on the side where the row will land.
        final dropAfter = dropping && candidates.first!.position < row.position;
        const dropSide = Line(AppColors.accent, 3);
        return Lined(
          color: active ? AppColors.accentTint : AppColors.header,
          edges: [
            Edges(
              right: active
                  ? const Line(AppColors.accent, 2)
                  : const Line(AppColors.headerLine),
              bottom: const Line(AppColors.headerLine),
            ),
            if (selected)
              selectionFrameOpenOn(
                top: widget.selectionJoinsRowAbove,
                bottom: widget.selectionJoinsRowBelow,
              ),
            if (dropping && !dropAfter) const Edges(top: dropSide),
            if (dropAfter) const Edges(bottom: dropSide),
          ],
          child: _numberCell(context, selectableNumber),
        );
      },
    );
  }

  void _explainWhySortedRowsDoNotMove(ColumnDef sortColumn) {
    final view = ref.read(viewSpecProvider(widget.row.sheetId).notifier);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          // Without it, the action would keep the message until it is used.
          persist: false,
          content: Text(
            'Les lignes sont triées par « ${sortColumn.label} » : retirez le '
            'tri pour les déplacer.',
          ),
          action: SnackBarAction(
            label: 'Retirer le tri',
            onPressed: view.clearSort,
          ),
        ),
      );
  }

  /// The label of the dragged row follows the pointer beside the row numbers,
  /// rather than on them: the drop marker stays in view.
  static Offset _besideTheRowNumbers(
    Draggable<Object> draggable,
    BuildContext context,
    Offset position,
  ) {
    final number = context.findRenderObject()! as RenderBox;
    final pointer = number.globalToLocal(position);
    return Offset(pointer.dx - number.size.width - 6, pointer.dy);
  }

  Widget _numberCell(BuildContext context, Widget selectableNumber) {
    final row = widget.row;
    final number = row.position + 1;
    return SizedBox(
      width: PixelScale.snap(context, AppSizes.rowHeaderWidth),
      height: widget.height,
      child: Stack(
        children: [
          // The menu opens below the number. Its button is nothing: the
          // number lies above it, so that a click on the number closes the
          // menu like a click anywhere else, as for a column header.
          Positioned.fill(
            child: Popover(
              controller: _menu,
              width: 220,
              anchorBuilder: (context, toggle, isOpen) =>
                  const SizedBox.expand(),
              panelBuilder: (context, close) => Consumer(
                builder: (context, ref, _) {
                  final selectedRows = ref.watch(selectedWholeRowsProvider);
                  final deletesSelectedRows =
                      selectedRows.length > 1 &&
                      selectedRows.any((selected) => selected.id == row.id);
                  return PanelItem(
                    icon: AppIcons.delete,
                    label: deletesSelectedRows
                        ? 'Supprimer les ${selectedRows.length} lignes'
                        : 'Supprimer la ligne $number',
                    danger: true,
                    onTap: () {
                      close();
                      deleteRows(
                        this.context,
                        deletesSelectedRows ? selectedRows : [row],
                      );
                    },
                  );
                },
              ),
            ),
          ),
          Positioned.fill(
            child: Tooltip(
              message: 'Clic droit : options de la ligne $number',
              waitDuration: const Duration(milliseconds: 600),
              child: selectableNumber,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 6,
            child: Semantics(
              container: true,
              label: 'Régler la hauteur de la ligne ${row.position + 1}',
              child: ResizeGrip(
                vertical: false,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeRow,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onSecondaryTap: _menu.toggle,
                    onVerticalDragStart: (_) => _dragHeight = widget.height,
                    onVerticalDragUpdate: (details) {
                      final start = _dragHeight;
                      if (start == null) return;
                      _dragHeight = start + details.delta.dy;
                      ref
                          .read(rowResizeProvider.notifier)
                          .update(
                            row.id.value,
                            _dragHeight!
                                .clamp(SheetRow.minHeight, SheetRow.maxHeight)
                                .toDouble(),
                          );
                    },
                    onVerticalDragEnd: (_) async {
                      final height = _dragHeight;
                      _dragHeight = null;
                      if (height != null) {
                        await ref
                            .read(workbookServiceProvider)
                            .resizeRow(row, height);
                      }
                      ref.read(rowResizeProvider.notifier).end();
                    },
                    onDoubleTap: () =>
                        ref.read(workbookServiceProvider).resizeRow(row, null),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({
    required this.tooltip,
    required this.onPressed,
    this.width = size,
  });

  static const double size = 36;

  final String tooltip;
  final VoidCallback onPressed;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: PixelScale.snap(context, width),
      height: PixelScale.snap(context, AppSizes.rowHeight),
      child: Tooltip(
        message: tooltip,
        child: AppInkWell(
          onTap: onPressed,
          child: Semantics(
            button: true,
            label: tooltip,
            child: const Center(
              child: AppIcon(AppIcons.plus, color: AppColors.textMuted),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for confirmation if the rows hold values. Undone in one step.
Future<void> deleteRows(BuildContext context, List<SheetRow> rows) async {
  if (rows.isEmpty) return;
  // The menu that starts the deletion closes right away: the provider container
  // is kept rather than the ref of a widget, which may no longer be usable
  // after the confirmation.
  final container = ProviderScope.containerOf(context, listen: false);
  final service = container.read(workbookServiceProvider);
  final filled = rows.fold(0, (count, row) => count + row.cells.length);
  if (filled > 0) {
    final rowNumbers = numbersInFrench(
      [for (final row in rows) row.position + 1]..sort(),
    );
    final whatIsLost = switch ((rows.length, filled)) {
      (1, 1) => 'Sa valeur sera supprimée.',
      (1, _) => 'Ses $filled valeurs seront supprimées.',
      (_, 1) => 'Lignes $rowNumbers. Leur seule valeur sera supprimée.',
      _ => 'Lignes $rowNumbers. Leurs $filled valeurs seront supprimées.',
    };
    final confirmed = await confirmDelete(
      context,
      title: switch (rows) {
        [final row] => 'Supprimer la ligne ${row.position + 1} ?',
        _ => 'Supprimer les ${rows.length} lignes ?',
      },
      message: '$whatIsLost Ctrl+Z annule la suppression.',
    );
    if (!confirmed) return;
  }
  await service.deleteRows(rows);
  final deletedIds = {for (final row in rows) row.id};
  if (container.read(selectionProvider)?.wholeRowIds.any(deletedIds.contains) ??
      false) {
    container.read(selectionProvider.notifier).clear();
  }
}

final class _Signal extends ChangeNotifier {
  void send() => notifyListeners();
}
