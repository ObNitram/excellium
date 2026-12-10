import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/pixel_lines.dart';
import '../formulas/formula_text.dart';
import '../views/view_providers.dart';
import 'calc_cell_view.dart';
import 'columns_in_view.dart';
import 'grid_providers.dart';

/// Its category, the label of the referenced row, or "Sans statut" for the rows
/// without a value.
String groupName(WidgetRef ref, ColumnDef column, RowGroup group) {
  if (group.categoryId case final id?) {
    return column.categoryOfId(id)?.name ?? '';
  }
  if (group.reference case final id?) {
    final target = column.reference?.targetSheetId;
    final labels = target == null
        ? const <RowId, String>{}
        : ref.watch(rowLabelsProvider(target));
    return labels[id] ?? 'Ligne supprimée';
  }
  final name = column.name.trim();
  return name.isEmpty ? 'Sans valeur' : 'Sans ${name.toLowerCase()}';
}

/// On the left, over the width of the first column, the label of the group: a
/// click folds or unfolds it. Below each other column, a calc cell: its content
/// applies to all the groups, and each group evaluates it on its own rows.
class GroupHeader extends ConsumerWidget {
  const GroupHeader({
    super.key,
    required this.column,
    required this.group,
    required this.columns,
    required this.columnsInView,
    required this.widthOf,
    required this.first,
  });

  static const double height = 36;

  /// Above a group, to set it apart from the previous one.
  static const double gap = 14;

  final ColumnDef column;
  final RowGroup group;
  final List<ColumnDef> columns;

  /// Only these get their calc cell built.
  final ColumnsInView columnsInView;

  final double Function(ColumnDef column) widthOf;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = groupName(ref, column, group);
    final count = group.rows.length;
    final countText = count == 0
        ? 'Aucune ligne'
        : '$count ${count > 1 ? 'lignes' : 'ligne'}';
    final collapsed = ref.watch(
      collapsedGroupsProvider.select(
        (ids) => ids.contains(CollapsedGroups.idOf(column, group)),
      ),
    );
    final formulas = ref.watch(sheetFormulasProvider(column.sheetId));
    final selection = ref.watch(selectionProvider);
    final labelWidth =
        PixelScale.snap(context, AppSizes.rowHeaderWidth) +
        (columns.isEmpty ? 0 : widthOf(columns.first));

    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : PixelScale.snap(context, gap)),
      child: LinedBox(
        height: height,
        color: AppColors.header,
        // The top line is drawn on top, without taking any room.
        edges: [
          Edges(
            top: first ? null : const Line(AppColors.headerLine),
            bottom: const Line(AppColors.headerLine),
          ),
        ],
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinedBox(
              width: labelWidth,
              edges: const [Edges(right: Line(AppColors.headerLine))],
              child: Semantics(
                button: true,
                expanded: !collapsed,
                label: 'Groupe $name, $countText',
                excludeSemantics: true,
                child: AppInkWell(
                  onTap: () => ref
                      .read(collapsedGroupsProvider.notifier)
                      .toggle(column, group),
                  // As in the mockup, what exceeds the width of the first
                  // column is clipped.
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.centerLeft,
                      minWidth: 0,
                      maxWidth: double.infinity,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 18, right: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              AppIcons.chevronDown,
                              size: 10,
                              color: AppColors.text,
                              turns: collapsed ? 3 : 0,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              column.label,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (group.hasNoValue)
                              Text(
                                name,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSubtle,
                                ),
                              )
                            else
                              _GroupChip(
                                name,
                                color: column.pillColors[group.pillKey],
                              ),
                            const SizedBox(width: 8),
                            Text(
                              countText,
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // The first column lies under the label.
            ...cellsInView(
              columns: columns.skip(1).toList(),
              builds: (index, _) => columnsInView.contains(index + 1),
              widthOf: widthOf,
              cellOf: (_, other) => CalcCellView(
                label: 'Opération du groupe $name, colonne ${other.label}',
                display: calcDisplay(
                  formulas.calcCell(other.groupCalc, rows: group.rows),
                ),
                width: widthOf(other),
                height: height - 1,
                background: AppColors.header,
                bottomLine: false,
                selected:
                    selection is GroupCalcSelected &&
                    selection.columnId == other.id &&
                    selection.groupKey == group.key,
                onTap: () => ref
                    .read(selectionProvider.notifier)
                    .selectGroupCalc(other.id, group.key, edit: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Footer of a group: adds a row that already belongs to this group.
class GroupAddRow extends ConsumerWidget {
  const GroupAddRow({
    super.key,
    required this.sheet,
    required this.column,
    required this.group,
    required this.firstColumn,
  });

  static const double height = 30;

  final Sheet sheet;
  final ColumnDef column;
  final RowGroup group;

  /// The first displayed column: its cell gets selected after the addition.
  final ColumnDef? firstColumn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = groupName(ref, column, group);
    // The whole row can be clicked, not only its label.
    return Semantics(
      button: true,
      label: 'Ajouter une ligne au groupe $name',
      excludeSemantics: true,
      child: Material(
        color: AppColors.surface,
        child: AppInkWell(
          onTap: () async {
            final value = group.valueFor(column);
            if (value == null) return;
            final selection = ref.read(selectionProvider.notifier);
            final created = await ref
                .read(pendingSavesProvider.notifier)
                .addRowWith(sheet.id, {column.id: value});
            if (created == null) return;
            final target = firstColumn;
            if (target != null) {
              selection.select(created.id, target.id, edit: true);
            }
          },
          child: const LinedBox(
            height: height,
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.only(left: 16),
            edges: [Edges(bottom: Line(AppColors.gridLine))],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(AppIcons.plus, size: 12, color: AppColors.textMuted),
                SizedBox(width: 6),
                Text(
                  'Ajouter une ligne',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The name is truncated if the column is narrow.
class _GroupChip extends StatelessWidget {
  const _GroupChip(this.label, {required this.color});

  final String label;

  /// In 32-bit ARGB; `null` for the default tint.
  final int? color;

  @override
  Widget build(BuildContext context) {
    final background = pillBackground(color);
    return Container(
      height: 22,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textColorOn(background),
        ),
      ),
    );
  }
}
