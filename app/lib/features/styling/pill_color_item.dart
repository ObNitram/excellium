import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import 'colors.dart';

/// Item of the menu of a pill: opens, beside the menu, the colors to give to
/// every pill of [pillKey] in [column].
class PillColorItem extends ConsumerWidget {
  const PillColorItem({
    super.key,
    required this.column,
    required this.pillKey,
    required this.closeMenu,
  });

  final ColumnDef column;

  /// A category of a Category column, or the id of a row of the linked sheet
  /// in a Reference column.
  final String pillKey;

  /// Picking a color ends the choice: the menu closes with the colors.
  final VoidCallback closeMenu;

  /// Saturated enough for the square to show a hue to start from.
  static const _customColorToStartFrom = 0xFFC0C8FF;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = column.pillColors[pillKey];
    return Popover(
      width: ColorChoices.width,
      opensBesideEnclosingPanel: true,
      anchorBuilder: (context, toggle, isOpen) => PanelItem(
        key: const Key('pill-color'),
        icon: AppIcons.fill,
        label: 'Couleur',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ColorDot(pillBackground(current), size: 14),
            const SizedBox(width: 8),
            AppIcon(
              AppIcons.chevronRight,
              size: 10,
              color: isOpen ? AppColors.accent : AppColors.textMuted,
            ),
          ],
        ),
        onTap: toggle,
      ),
      panelBuilder: (context, _) => ColorChoices(
        title: 'Couleur de la puce',
        defaultLabel: 'Couleur par défaut',
        palette: fillColorTones,
        customColors: colorsMissingFrom(
          fillColorTones,
          column.pillColors.values,
        ),
        current: current,
        customColorToStartFrom: _customColorToStartFrom,
        onPicked: (color) {
          // Read before the menu closes: this item goes with it.
          final service = ref.read(workbookServiceProvider);
          closeMenu();
          service.setPillColor(column, pillKey, color);
        },
      ),
    );
  }
}
