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
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../columns/column_header.dart';
import '../views/view_providers.dart';
import 'calc_pane.dart';
import 'cell_view.dart';
import 'grid_providers.dart';
import 'grid_scrollbar.dart';
import 'group_rows.dart';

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

sealed class _TableListItem {
  const _TableListItem();
}

final class _RowItem extends _TableListItem {
  const _RowItem(this.row);

  final SheetRow row;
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

/// The button that adds a row, or a message.
final class _TailItem extends _TableListItem {
  const _TailItem();
}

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

  @override
  void initState() {
    super.initState();
    _gridScroll.addListener(() => _follow(_gridScroll, _calcScroll));
    _calcScroll.addListener(() => _follow(_calcScroll, _gridScroll));
  }

  @override
  void dispose() {
    _gridScroll.dispose();
    _rowsScroll.dispose();
    _calcScroll.dispose();
    super.dispose();
  }

  /// Scrolls just enough for the row that lies [top] below the first one, and
  /// is [height] tall, to be in view.
  void _bringRowIntoView(double top, double height) {
    if (!_rowsScroll.hasClients) return;
    final position = _rowsScroll.position;
    final bottom = top + height;
    final double target;
    if (top < position.pixels) {
      target = top;
    } else if (bottom > position.pixels + position.viewportDimension) {
      target = bottom - position.viewportDimension;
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
      return const Center(child: CircularProgressIndicator());
    }
    final columns = ref.watch(visibleColumnsProvider(sheet.id));
    final rows = ref.watch(visibleRowsProvider(sheet.id));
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

    final width =
        snap(AppSizes.rowHeaderWidth) +
        columns.fold<double>(0, (sum, column) => sum + widthOf(column)) +
        snap(_AddButton.size);

    final grouped = groupColumn != null && groups != null;
    final items = <_TableListItem>[
      if (grouped)
        for (final (index, group) in groups.indexed) ...[
          _GroupItem(group, first: index == 0),
          if (!collapsed.contains(
            CollapsedGroups.idOf(groupColumn, group),
          )) ...[
            for (final row in group.rows) _RowItem(row),
            if (!group.hasNoValue) _GroupAddItem(group),
          ],
        ]
      else
        for (final row in rows) _RowItem(row),
      const _TailItem(),
    ];

    double extentOf(_TableListItem item) => switch (item) {
      _RowItem(:final row) => heightOf(row),
      _GroupItem(:final first) =>
        (first ? 0 : snap(GroupHeader.gap)) + snap(GroupHeader.height),
      _GroupAddItem() => snap(GroupAddRow.height),
      _TailItem() => 0,
    };

    if (ref.watch(rowToRevealProvider) case final rowId?) {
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
        _bringRowIntoView(top, rowHeight);
        // Rows are laid out as they come into view, and how far the list
        // scrolls is only estimated until then: once there, the estimate is
        // better, and the row is brought into view again if it was missed.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _bringRowIntoView(top, rowHeight);
        });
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

    Widget buildItem(_TableListItem item) {
      switch (item) {
        case _TailItem():
          // The end of the scrolling falls on a whole pixel too.
          return PixelHeight(child: tail());

        case _GroupItem(:final group, :final first):
          return Align(
            alignment: Alignment.centerLeft,
            child: GroupHeader(
              column: groupColumn!,
              group: group,
              columns: columns,
              widthOf: widthOf,
              first: first,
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

        case _RowItem(:final row):
          final height = heightOf(row);
          return Row(
            children: [
              _RowNumber(
                row: row,
                height: height,
                active: selection is CellSelected && selection.rowId == row.id,
                selected: selection is RowSelected && selection.rowId == row.id,
              ),
              for (final column in columns)
                CellView(
                  row: row,
                  column: column,
                  width: widthOf(column),
                  height: height,
                  selected:
                      selection is CellSelected &&
                      selection.rowId == row.id &&
                      selection.columnId == column.id,
                  inSelectedColumnOrRow: switch (selection) {
                    ColumnSelected(:final columnId) => columnId == column.id,
                    RowSelected(:final rowId) => rowId == row.id,
                    _ => false,
                  },
                ),
            ],
          );
      }
    }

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
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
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
                            for (final column in columns)
                              ColumnHeader(
                                key: ValueKey(column.id),
                                column: column,
                                width: widthOf(column),
                                allColumns: allColumns,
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
                          child: CustomScrollView(
                            controller: _rowsScroll,
                            scrollBehavior:
                                GridScrollbar.withoutAutomaticScrollbar(
                                  context,
                                ),
                            semanticChildCount: items.length,
                            slivers: [
                              SliverList.builder(
                                itemCount: items.length,
                                itemBuilder: (context, index) =>
                                    buildItem(items[index]),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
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
/// - click: selects the whole row;
/// - right click: opens the menu of the row;
/// - bottom edge: sets the row height (double-click: default height).
class _RowNumber extends ConsumerStatefulWidget {
  const _RowNumber({
    required this.row,
    required this.height,
    required this.active,
    required this.selected,
  });

  final SheetRow row;
  final double height;

  /// A cell of the row is selected.
  final bool active;

  /// The whole row is selected.
  final bool selected;

  @override
  ConsumerState<_RowNumber> createState() => _RowNumberState();
}

class _RowNumberState extends ConsumerState<_RowNumber> {
  double? _dragHeight;
  final _menu = PopoverController();

  Future<void> _delete() => deleteRow(context, ref, widget.row);

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final selected = widget.selected;
    final row = widget.row;
    final number = row.position + 1;
    return Lined(
      color: active ? AppColors.accentTint : AppColors.header,
      edges: [
        Edges(
          right: active
              ? const Line(AppColors.accent, 2)
              : const Line(AppColors.headerLine),
          bottom: const Line(AppColors.headerLine),
        ),
        if (selected) selectionFrame,
      ],
      child: SizedBox(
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
                panelBuilder: (context, close) => PanelItem(
                  icon: AppIcons.delete,
                  label: 'Supprimer la ligne ${row.position + 1}',
                  danger: true,
                  onTap: () {
                    close();
                    _delete();
                  },
                ),
              ),
            ),
            Positioned.fill(
              child: Tooltip(
                message: 'Clic droit : options de la ligne $number',
                waitDuration: const Duration(milliseconds: 600),
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: 'Sélectionner la ligne $number',
                  // Without this Material, the hover would be painted under the
                  // background of the row.
                  child: Material(
                    type: MaterialType.transparency,
                    child: AppInkWell(
                      onTap: () => ref
                          .read(selectionProvider.notifier)
                          .selectRow(row.id),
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
                            color: active
                                ? AppColors.accent
                                : AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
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
                      onDoubleTap: () => ref
                          .read(workbookServiceProvider)
                          .resizeRow(row, null),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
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

/// Asks for confirmation if the row holds values.
Future<void> deleteRow(
  BuildContext context,
  WidgetRef ref,
  SheetRow row,
) async {
  final service = ref.read(workbookServiceProvider);
  if (!row.isEmpty) {
    final filled = row.cells.length;
    final confirmed = await confirmDelete(
      context,
      title: 'Supprimer la ligne ${row.position + 1} ?',
      message:
          '${filled > 1 ? 'Ses $filled valeurs seront supprimées' : 'Sa valeur sera supprimée'}'
          '. Ctrl+Z annule la suppression.',
    );
    if (!confirmed) return;
  }
  await service.deleteRow(row);
}
