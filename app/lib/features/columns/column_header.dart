import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/drag_data.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/double_tap.dart';
import '../../shared/name_field.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../grid/edge_auto_scroll.dart';
import '../grid/grid_providers.dart';
import '../grid/header_click.dart';
import '../views/view_providers.dart';
import 'column_menu.dart';

/// - click: selects the whole column; Ctrl+click adds it to the selected
///   columns or takes it out, Shift+click selects the columns up to it;
/// - double-click: renames it, right in the header;
/// - drag: moves the column, along with the other selected columns when it is
///   selected;
/// - arrow or right click: opens the menu of the column;
/// - right edge: resizes the column.
class ColumnHeader extends ConsumerStatefulWidget {
  const ColumnHeader({
    super.key,
    required this.column,
    required this.width,
    required this.allColumns,
    required this.shownColumnIds,
    required this.selectionJoinsColumnOnLeft,
    required this.selectionJoinsColumnOnRight,
  });

  final ColumnDef column;
  final double width;

  /// In the order of the sheet, hidden ones included: whether a dropped
  /// column lands before or after this one depends on it.
  final List<ColumnDef> allColumns;

  /// In display order, for Shift+click.
  final List<ColumnId> shownColumnIds;

  /// The column shown right before or after is selected too: the two share the
  /// frame of the selection.
  final bool selectionJoinsColumnOnLeft;
  final bool selectionJoinsColumnOnRight;

  @override
  ConsumerState<ColumnHeader> createState() => _ColumnHeaderState();
}

class _ColumnHeaderState extends ConsumerState<ColumnHeader> {
  double? _dragStartWidth;
  final _doubleTap = DoubleTap();
  final _menu = PopoverController();

  bool _renaming = false;

  @override
  void dispose() {
    _doubleTap.dispose();
    super.dispose();
  }

  /// A click selects the column right away; a second close click renames it.
  /// The double-click is detected here rather than by the gesture detector,
  /// which would delay every single click to wait for the second one.
  ///
  /// A click with Ctrl or Shift only changes the selection: two of them in a
  /// row do not rename.
  void _onTap() {
    final click = HeaderClick.fromKeyboard();
    ref
        .read(selectionProvider.notifier)
        .clickColumnHeader(
          column.id,
          click,
          shownColumnIds: widget.shownColumnIds,
        );
    if (click == HeaderClick.plain && _doubleTap.tap()) _rename();
  }

  void _rename() => setState(() => _renaming = true);

  ColumnDef get column => widget.column;

  /// The dropped columns take the place of this one, as a tab does: a column
  /// dropped on its neighbor swaps with it.
  void _move(ColumnDrag drag) => ref
      .read(workbookServiceProvider)
      .moveColumns(
        column.sheetId,
        drag.movedIds,
        grabbed: drag.id,
        target: column.id,
      );

  int _indexOf(ColumnId id) => widget.allColumns.indexWhere((c) => c.id == id);

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(selectionProvider);
    final spec = ref.watch(viewSpecProvider(column.sheetId));
    final columnSelected =
        selection?.wholeColumnIds.contains(column.id) ?? false;
    final active = switch (selection) {
      CellSelected(:final columnId) => columnId == column.id,
      CellRangeSelected() =>
        selection.columnIdsAmong(widget.shownColumnIds).contains(column.id),
      _ => false,
    };
    final sort = spec.query.sort;
    final sorted = sort?.columnId == column.id;
    final filtered = spec.query.activeFilters.containsKey(column.id);
    final color = active ? AppColors.accent : AppColors.textMuted;

    final draggedColumnIds = columnSelected
        ? {
            for (final id in widget.shownColumnIds)
              if (selection!.wholeColumnIds.contains(id)) id,
          }
        : {column.id};
    final movedByDrag = ref.watch(
      columnsMovedByDragProvider.select((ids) => ids.contains(column.id)),
    );
    final columnsMovedByDrag = ref.read(columnsMovedByDragProvider.notifier);

    return DragTarget<ColumnDrag>(
      onWillAcceptWithDetails: (details) =>
          !details.data.movedIds.contains(column.id),
      onAcceptWithDetails: (details) => _move(details.data),
      builder: (context, candidates, _) {
        final dropping = candidates.isNotEmpty;
        // The drop marker is on the side where the column will land.
        final dropAfter =
            dropping && _indexOf(candidates.first!.id) < _indexOf(column.id);
        const dropSide = Line(AppColors.accent, 3);
        // As in the mockup: the column of the selected cell has a tinted header
        // with a 2 px underline; an entirely selected column is surrounded by a
        // 2 px frame, drawn on top so as not to shift the content.
        return Lined(
          color: active ? AppColors.accentTint : AppColors.header,
          edges: [
            Edges(
              right: const Line(AppColors.headerLine),
              bottom: active
                  ? const Line(AppColors.accent, 2)
                  : const Line(AppColors.headerLine),
            ),
            if (columnSelected)
              selectionFrameOpenOn(
                left: widget.selectionJoinsColumnOnLeft,
                right: widget.selectionJoinsColumnOnRight,
              ),
            if (dropping && !dropAfter) const Edges(left: dropSide),
            if (dropAfter) const Edges(right: dropSide),
          ],
          child: SizedBox(
            width: widget.width,
            height: PixelScale.snap(context, AppSizes.rowHeight),
            child: Stack(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _renaming
                          ? _NameEditor(
                              column: column,
                              onDone: () {
                                if (mounted) setState(() => _renaming = false);
                              },
                            )
                          : Draggable<ColumnDrag>(
                              data: ColumnDrag(
                                column.id,
                                movedIds: draggedColumnIds,
                              ),
                              axis: Axis.horizontal,
                              onDragStarted: () {
                                columnsMovedByDrag.start(draggedColumnIds);
                                GridDragAutoScroll.follow(
                                  context,
                                  Axis.horizontal,
                                );
                              },
                              // Unlike onDragEnd, called even once the grabbed
                              // column has scrolled out of the grid.
                              onDragCompleted: columnsMovedByDrag.end,
                              onDraggableCanceled: (_, _) =>
                                  columnsMovedByDrag.end(),
                              feedback: HeaderDragFeedback(
                                label: draggedColumnIds.length == 1
                                    ? column.label
                                    : '${draggedColumnIds.length} colonnes',
                              ),
                              child: movedByDrag
                                  ? const Opacity(
                                      opacity: 0.4,
                                      child: SizedBox.expand(),
                                    )
                                  : Semantics(
                                      button: true,
                                      selected: columnSelected,
                                      label:
                                          'Sélectionner la colonne ${column.label}',
                                      child: AppInkWell(
                                        onTap: _onTap,
                                        onSecondaryTap: _menu.toggle,
                                        hoverColor: AppColors.hoverOnTint,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: 6,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  column.label,
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight:
                                                        active || columnSelected
                                                        ? FontWeight.w600
                                                        : FontWeight.w500,
                                                    color: color,
                                                  ),
                                                ),
                                              ),
                                              if (sorted) ...[
                                                const SizedBox(width: 6),
                                                AppIcon(
                                                  sort!.ascending
                                                      ? AppIcons
                                                            .sortAscendingBold
                                                      : AppIcons
                                                            .sortDescendingBold,
                                                  size: 12,
                                                  color: AppColors.accent,
                                                  semanticLabel:
                                                      'Colonne triée',
                                                ),
                                              ],
                                              if (spec.groupBy ==
                                                  column.id) ...[
                                                const SizedBox(width: 6),
                                                const AppIcon(
                                                  AppIcons.groupBold,
                                                  size: 12,
                                                  color: AppColors.accent,
                                                  semanticLabel:
                                                      'Colonne de regroupement',
                                                ),
                                              ],
                                              if (filtered) ...[
                                                const SizedBox(width: 6),
                                                const AppIcon(
                                                  AppIcons.filterFilled,
                                                  size: 12,
                                                  color: AppColors.accent,
                                                  semanticLabel:
                                                      'Colonne filtrée',
                                                ),
                                                const SizedBox(width: 4),
                                              ],
                                              const SizedBox(width: 6),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                    ),
                    Popover(
                      controller: _menu,
                      width: 288,
                      dx: 24 - widget.width,
                      anchorBuilder: (context, toggle, isOpen) => Tooltip(
                        message: 'Options de la colonne ${column.label}',
                        // Without this Material, the hover would be painted
                        // under the background of the header.
                        child: Material(
                          type: MaterialType.transparency,
                          child: AppInkWell(
                            onTap: toggle,
                            onSecondaryTap: toggle,
                            hoverColor: AppColors.hoverOnTint,
                            child: Lined(
                              edges: [
                                Edges(
                                  left: Line(
                                    active
                                        ? AppColors.accentTint30
                                        : AppColors.headerLine,
                                  ),
                                ),
                              ],
                              child: Container(
                                width: 24,
                                height: AppSizes.rowHeight,
                                alignment: Alignment.center,
                                child: AppIcon(
                                  AppIcons.chevronDown,
                                  size: 10,
                                  color: color,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      panelBuilder: (context, close) => ColumnMenu(
                        column: column,
                        close: close,
                        onRename: _rename,
                      ),
                    ),
                  ],
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 8,
                  child: Semantics(
                    container: true,
                    label: 'Régler la largeur de la colonne ${column.label}',
                    child: ResizeGrip(
                      vertical: true,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeColumn,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onSecondaryTap: _menu.toggle,
                          onHorizontalDragStart: (_) =>
                              _dragStartWidth = widget.width,
                          onHorizontalDragUpdate: (details) {
                            final start = _dragStartWidth;
                            if (start == null) return;
                            _dragStartWidth = start + details.delta.dx;
                            ref
                                .read(columnResizeProvider.notifier)
                                .update(
                                  column.id.value,
                                  _dragStartWidth!
                                      .clamp(
                                        ColumnDef.minWidth,
                                        ColumnDef.maxWidth,
                                      )
                                      .toDouble(),
                                );
                          },
                          onHorizontalDragEnd: (_) async {
                            final width = _dragStartWidth;
                            _dragStartWidth = null;
                            if (width != null) {
                              await ref
                                  .read(workbookServiceProvider)
                                  .resizeColumn(column, width);
                            }
                            ref.read(columnResizeProvider.notifier).end();
                          },
                          onDoubleTap: () => ref
                              .read(workbookServiceProvider)
                              .resizeColumn(column, ColumnDef.defaultWidth),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Takes the place of the name, up to the arrow. An empty name
/// restores the letter of the column.
class _NameEditor extends ConsumerWidget {
  const _NameEditor({required this.column, required this.onDone});

  final ColumnDef column;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Lined(
    color: AppColors.surface,
    edges: const [selectionFrame],
    child: NameField(
      name: column.name,
      semanticLabel: 'Nom de la colonne ${column.letter}',
      hint: column.letter,
      height: AppSizes.rowHeight,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: AppColors.text,
      ),
      onSave: (name) =>
          ref.read(workbookServiceProvider).renameColumn(column, name),
      onDone: onDone,
    ),
  );
}

/// Follows the pointer while a column, or a row, is dragged to another place.
class HeaderDragFeedback extends StatelessWidget {
  const HeaderDragFeedback({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      color: AppColors.accent,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
