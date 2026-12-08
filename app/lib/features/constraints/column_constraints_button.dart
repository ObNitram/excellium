import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import 'column_constraints_panel.dart';

/// In the edit bar, right of the type of the column: opens its constraints, as
/// its menu does. Tinted when the column has some.
class ColumnConstraintsButton extends StatelessWidget {
  const ColumnConstraintsButton({super.key, required this.column});

  final ColumnDef column;

  @override
  Widget build(BuildContext context) => Popover(
    width: columnConstraintsPanelWidth,
    anchorBuilder: (context, toggle, isOpen) => IconBtn(
      key: const Key('edit-bar-constraints'),
      tooltip:
          'Contraintes de la colonne : '
          '${constraintsSummary(column).toLowerCase()}',
      icon: AppIcons.constraints,
      on: isOpen,
      color: column.constraints.isEmpty
          ? AppColors.textSubtle
          : AppColors.accent,
      onPressed: toggle,
    ),
    panelBuilder: (context, close) => ColumnConstraintsPanel(column: column),
  );
}
