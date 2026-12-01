import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../formulas/formula_text.dart';
import 'calc_cell_view.dart';
import 'grid_providers.dart';
import 'grid_scrollbar.dart';

const int calcRowCount = 12;

const double calcRowHeight = 30;

/// Separates the table from the calc pane.
///
/// The "Calculs" button folds or unfolds the pane. The rest of the bar is
/// dragged to set its height; pulled all the way down, it folds the pane. A
/// double-click restores the original height.
class CalcPaneBar extends ConsumerStatefulWidget {
  const CalcPaneBar({super.key});

  static const double height = 24;

  @override
  ConsumerState<CalcPaneBar> createState() => _CalcPaneBarState();
}

class _CalcPaneBarState extends ConsumerState<CalcPaneBar> {
  double? _dragHeight;

  @override
  Widget build(BuildContext context) {
    final pane = ref.watch(calcPaneProvider);
    final notifier = ref.read(calcPaneProvider.notifier);
    return LinedBox(
      height: CalcPaneBar.height,
      color: AppColors.header,
      edges: [
        Edges(
          top: const Line(AppColors.fieldBorder),
          bottom: pane.hidden ? null : const Line(AppColors.headerLine),
        ),
      ],
      child: Row(
        children: [
          Semantics(
            button: true,
            expanded: !pane.hidden,
            label: pane.hidden
                ? 'Déplier les cases de calcul'
                : 'Replier les cases de calcul',
            excludeSemantics: true,
            child: AppInkWell(
              onTap: notifier.toggle,
              child: Padding(
                padding: const EdgeInsets.only(left: 10, right: 12),
                child: Row(
                  children: [
                    // When folded, the arrow points up.
                    AppIcon(
                      AppIcons.chevronDown,
                      size: 10,
                      color: AppColors.textSubtle,
                      turns: pane.hidden ? 2 : 0,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'Calculs',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSubtle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!pane.hidden)
            Expanded(
              child: Semantics(
                container: true,
                label: 'Régler la hauteur des cases de calcul',
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeRow,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (_) => _dragHeight = pane.height,
                    onVerticalDragUpdate: (details) {
                      final start = _dragHeight;
                      if (start == null) return;
                      // Dragging up makes the pane taller.
                      final next = start - details.delta.dy;
                      _dragHeight = next;
                      if (next < CalcPane.collapseBelow) {
                        _dragHeight = null;
                        notifier.hide();
                      } else {
                        notifier.setHeight(next);
                      }
                    },
                    onVerticalDragEnd: (_) => _dragHeight = null,
                    onDoubleTap: notifier.reset,
                    // The grip is centered on the window, as in the mockup (80
                    // px are reserved on the right).
                    child: Padding(
                      padding: const EdgeInsets.only(right: 80),
                      child: Center(
                        child: Container(
                          width: 40,
                          height: 3,
                          decoration: BoxDecoration(
                            color: AppColors.fieldBorder,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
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

/// A free grid below the table, aligned on its columns. It scrolls vertically
/// with its own scrollbar; horizontally, it follows the table through
/// [horizontal], and the scrollbar of the table moves both.
class CalcGrid extends ConsumerStatefulWidget {
  const CalcGrid({
    super.key,
    required this.sheet,
    required this.columns,
    required this.widthOf,
    required this.contentWidth,
    required this.horizontal,
  });

  final Sheet sheet;

  /// In table order.
  final List<ColumnDef> columns;
  final double Function(ColumnDef column) widthOf;

  /// Width of the content of the table, so as to scroll by the same distance.
  final double contentWidth;
  final ScrollController horizontal;

  @override
  ConsumerState<CalcGrid> createState() => _CalcGridState();
}

class _CalcGridState extends ConsumerState<CalcGrid> {
  final _vertical = PixelScrollController();

  @override
  void dispose() {
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final formulas = ref.watch(sheetFormulasProvider(widget.sheet.id));
    final selection = ref.watch(selectionProvider);
    final scale = PixelScale.of(context);
    _vertical.scale = scale;
    return GridScrollbar(
      axis: Axis.vertical,
      controller: _vertical,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = widget.contentWidth < constraints.maxWidth
              ? constraints.maxWidth
              : widget.contentWidth;
          return ColoredBox(
            color: AppColors.surface,
            child: SingleChildScrollView(
              controller: widget.horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: CustomScrollView(
                  controller: _vertical,
                  scrollBehavior: GridScrollbar.withoutAutomaticScrollbar(
                    context,
                  ),
                  semanticChildCount: calcRowCount,
                  slivers: [
                    SliverFixedExtentList.builder(
                      itemCount: calcRowCount,
                      itemExtent: PixelScale.snapTo(scale, calcRowHeight),
                      itemBuilder: (context, index) => Row(
                        children: [
                          LinedBox(
                            width: AppSizes.rowHeaderWidth,
                            height: calcRowHeight,
                            alignment: Alignment.center,
                            color: AppColors.header,
                            edges: const [headerEdges],
                            child: ExcludeSemantics(
                              child: Text(
                                '${index + 1}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ),
                          for (final column in widget.columns)
                            CalcCellView(
                              label:
                                  'Case de calcul ${index + 1}, colonne '
                                  '${column.label}',
                              display: calcDisplay(
                                formulas.calcCell(
                                  column.calcCells[index] ?? '',
                                ),
                              ),
                              width: widget.widthOf(column),
                              height: calcRowHeight,
                              background: AppColors.calcSurface,
                              selected:
                                  selection is CalcCellSelected &&
                                  selection.index == index &&
                                  selection.columnId == column.id,
                              onTap: () => ref
                                  .read(selectionProvider.notifier)
                                  .selectCalcCell(index, column.id, edit: true),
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
    );
  }
}
