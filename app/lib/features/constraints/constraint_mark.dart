import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../grid/grid_providers.dart';
import 'constraint_text.dart';

/// The worst severity among the constraints the cell breaks, and their
/// explanation; `null` when it breaks none. A record: a widget that selects it
/// rebuilds only when the status of its own cell changes.
typedef BrokenConstraints = ({ConstraintSeverity severity, String text});

BrokenConstraints? brokenConstraintsOfCell(
  SheetConstraintViolations violations,
  RowId rowId,
  ColumnId columnId,
) {
  final ofCell = violations.of(rowId, columnId);
  if (ofCell.isEmpty) return null;
  return (severity: worstSeverity(ofCell)!, text: cellViolationsText(ofCell));
}

Color severityColor(ConstraintSeverity severity) => switch (severity) {
  ConstraintSeverity.warning => AppColors.warning,
  ConstraintSeverity.error => AppColors.danger,
};

/// A small triangle in the top right corner of a cell that breaks a constraint
/// of its column, like the mark of a comment in a spreadsheet.
class ConstraintMark extends StatelessWidget {
  const ConstraintMark({super.key, required this.severity});

  final ConstraintSeverity severity;

  static const double size = 7;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(size),
    painter: _CornerTriangle(severityColor(severity)),
  );
}

class _CornerTriangle extends CustomPainter {
  _CornerTriangle(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_CornerTriangle oldDelegate) => oldDelegate.color != color;
}

/// Beside the editor of the selected cell, when it breaks a constraint of its
/// column: the explanation is in the tooltip. Nothing otherwise.
class CellConstraintStatus extends ConsumerWidget {
  const CellConstraintStatus({
    super.key,
    required this.row,
    required this.column,
  });

  final SheetRow row;
  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brokenConstraints = ref.watch(
      constraintViolationsProvider(row.sheetId).select(
        (violations) => brokenConstraintsOfCell(violations, row.id, column.id),
      ),
    );
    if (brokenConstraints == null) return const SizedBox.shrink();
    final (:severity, :text) = brokenConstraints;
    return Tooltip(
      message: text,
      child: SizedBox.square(
        key: const Key('cell-constraint-status'),
        dimension: 28,
        child: Center(
          child: AppIcon(
            severity == ConstraintSeverity.error
                ? AppIcons.error
                : AppIcons.warning,
            size: 16,
            color: severityColor(severity),
            semanticLabel: text,
          ),
        ),
      ),
    );
  }
}
