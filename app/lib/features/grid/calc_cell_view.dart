import 'package:material_ui/material_ui.dart';

import '../../shared/app_ink_well.dart';
import '../../app/theme.dart';
import '../../shared/pixel_lines.dart';
import '../formulas/formula_text.dart';

/// At the bottom of the grid, or on a group row. Its content is entered in the
/// edit bar.
class CalcCellView extends StatelessWidget {
  const CalcCellView({
    super.key,
    required this.label,
    required this.display,
    required this.width,
    required this.height,
    required this.selected,
    required this.onTap,
    this.background = AppColors.surface,
    this.bottomLine = true,
  });

  /// For accessibility, for example "Case de calcul 1, colonne Budget".
  final String label;
  final CalcDisplay display;
  final double width;
  final double height;
  final bool selected;
  final VoidCallback onTap;
  final Color background;
  final bool bottomLine;

  @override
  Widget build(BuildContext context) {
    final failed = display.error != null;
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      child: AppInkWell(
        // Not a button as far as the mouse is concerned.
        mouseCursor: SystemMouseCursors.basic,
        onTap: onTap,
        child: LinedBox(
          width: width,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: display.isNumber
              ? Alignment.centerRight
              : Alignment.centerLeft,
          color: background,
          // The selection frame is drawn on top, so that the content does not
          // move.
          edges: [
            Edges(
              right: const Line(AppColors.gridLine),
              bottom: bottomLine ? const Line(AppColors.gridLine) : null,
            ),
            if (selected) selectionFrame,
          ],
          child: Text(
            display.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: failed
                  ? AppColors.danger
                  : (display.isValue ? AppColors.text : AppColors.textSubtle),
              fontWeight: display.isValue ? FontWeight.w600 : FontWeight.w400,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}
