import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../grid/grid_providers.dart';
import '../schema/schema_providers.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'constraint_mark.dart';

/// In the title bar: how many cells of the sheet on screen break a constraint,
/// by severity, as an icon followed by a number. A click selects the next one.
/// Nothing when every cell respects the constraints of its column.
class ConstraintViolationsButton extends ConsumerWidget {
  const ConstraintViolationsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheet = ref.watch(activeSheetProvider);
    if (sheet == null) return const SizedBox.shrink();
    final violations = ref.watch(constraintViolationsProvider(sheet.id));
    if (violations.isEmpty) return const SizedBox.shrink();
    final warnings = violations.countOfCellsWhoseWorstIs(
      ConstraintSeverity.warning,
    );
    final errors = violations.countOfCellsWhoseWorstIs(
      ConstraintSeverity.error,
    );
    final counts = [
      if (warnings > 0) '${_cells(warnings)} en avertissement',
      if (errors > 0) '${_cells(errors)} en erreur',
    ].join(' et ');
    return Tooltip(
      message:
          '$counts dans « ${sheet.name} » : une valeur ne respecte pas une '
          'contrainte de sa colonne. Cliquer pour aller à la suivante.',
      child: AppInkWell(
        key: const Key('constraint-violations'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => _selectNext(ref, sheet.id, violations),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (warnings > 0)
                _Count(
                  icon: AppIcons.warning,
                  severity: ConstraintSeverity.warning,
                  count: warnings,
                ),
              if (warnings > 0 && errors > 0) const SizedBox(width: 10),
              if (errors > 0)
                _Count(
                  icon: AppIcons.error,
                  severity: ConstraintSeverity.error,
                  count: errors,
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _cells(int count) =>
      count == 1 ? '1 cellule' : '$count cellules';

  /// The first cell after the selected one, in the order of the grid, among
  /// the rows and the columns the view shows; back to the first at the end.
  static void _selectNext(
    WidgetRef ref,
    SheetId sheetId,
    SheetConstraintViolations violations,
  ) {
    final rows = ref.read(displayedRowsProvider(sheetId));
    final columns = ref.read(visibleColumnsProvider(sheetId));
    final selected = ref.read(selectedCellProvider);
    final selectedRowIndex = rows.indexWhere(
      (row) => row.id == selected?.row.id,
    );
    final selectedColumnIndex = columns.indexWhere(
      (column) => column.id == selected?.column.id,
    );
    ({RowId rowId, ColumnId columnId})? first;
    ({RowId rowId, ColumnId columnId})? next;
    for (final (rowIndex, row) in rows.indexed) {
      for (final (columnIndex, column) in columns.indexed) {
        if (violations.of(row.id, column.id).isEmpty) continue;
        final cell = (rowId: row.id, columnId: column.id);
        first ??= cell;
        final isAfterSelection =
            rowIndex > selectedRowIndex ||
            (rowIndex == selectedRowIndex && columnIndex > selectedColumnIndex);
        if (isAfterSelection) {
          next = cell;
          break;
        }
      }
      if (next != null) break;
    }
    // The view may hide them all.
    final target = next ?? first;
    if (target == null) return;
    ref.read(schemaDiagramOpenProvider.notifier).close();
    ref.read(selectionProvider.notifier).select(target.rowId, target.columnId);
    ref
        .read(rowToRevealProvider.notifier)
        .reveal(target.rowId, columnId: target.columnId);
  }
}

class _Count extends StatelessWidget {
  const _Count({
    required this.icon,
    required this.severity,
    required this.count,
  });

  final AppIconData icon;
  final ConstraintSeverity severity;
  final int count;

  @override
  Widget build(BuildContext context) {
    final color = severityColor(severity);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          '$count',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}
