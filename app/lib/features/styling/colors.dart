import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../grid/grid_providers.dart';
import 'custom_color_panel.dart';

/// [name] is meant for the tooltip and for accessibility.
typedef NamedColor = ({int value, String name});

/// One line per tone, from the lightest, with the same hue in each column. Even
/// the lightest tone keeps a contrast of 4.5:1 with a white background.
const List<List<NamedColor>> textColorTones = [
  [
    (value: 0xFF5A6270, name: 'Gris'),
    (value: 0xFFB3261E, name: 'Rouge'),
    (value: 0xFFB4480F, name: 'Orange'),
    (value: 0xFF8A6D00, name: 'Jaune'),
    (value: 0xFF027835, name: 'Vert'),
    (value: 0xFF0B6E63, name: 'Turquoise'),
    (value: 0xFF026A9D, name: 'Azur'),
    (value: 0xFF3D4FD6, name: 'Bleu'),
    (value: 0xFF6B3FA0, name: 'Violet'),
    (value: 0xFFA43068, name: 'Rose'),
  ],
  [
    (value: 0xFF3A414C, name: 'Gris foncé'),
    (value: 0xFF89221C, name: 'Rouge foncé'),
    (value: 0xFF812F01, name: 'Orange foncé'),
    (value: 0xFF5F4A02, name: 'Jaune foncé'),
    (value: 0xFF015E28, name: 'Vert foncé'),
    (value: 0xFF025956, name: 'Turquoise foncé'),
    (value: 0xFF00537C, name: 'Azur foncé'),
    (value: 0xFF334398, name: 'Bleu foncé'),
    (value: 0xFF5C348B, name: 'Violet foncé'),
    (value: 0xFF832151, name: 'Rose foncé'),
  ],
  [
    (value: 0xFF1C2026, name: 'Noir'),
    (value: 0xFF651914, name: 'Rouge très foncé'),
    (value: 0xFF602101, name: 'Orange très foncé'),
    (value: 0xFF463601, name: 'Jaune très foncé'),
    (value: 0xFF01451B, name: 'Vert très foncé'),
    (value: 0xFF01413F, name: 'Turquoise très foncé'),
    (value: 0xFF013C5B, name: 'Azur très foncé'),
    (value: 0xFF243170, name: 'Bleu très foncé'),
    (value: 0xFF432666, name: 'Violet très foncé'),
    (value: 0xFF60183B, name: 'Rose très foncé'),
  ],
];

/// One line per tone, from the lightest, with the same hue in each column. Even
/// the strongest tone keeps a contrast of 7:1 with the default text color.
const List<List<NamedColor>> fillColorTones = [
  [
    (value: 0xFFF4F5F7, name: 'Gris très clair'),
    (value: 0xFFFDECEA, name: 'Rouge très clair'),
    (value: 0xFFFFF0E0, name: 'Orange très clair'),
    (value: 0xFFFFF8D6, name: 'Jaune très clair'),
    (value: 0xFFE6F4EA, name: 'Vert très clair'),
    (value: 0xFFDEF6F4, name: 'Turquoise très clair'),
    (value: 0xFFE1F3FF, name: 'Azur très clair'),
    (value: 0xFFE4E6F9, name: 'Bleu très clair'),
    (value: 0xFFF0E8F8, name: 'Violet très clair'),
    (value: 0xFFFFEAF1, name: 'Rose très clair'),
  ],
  [
    (value: 0xFFE3E6EA, name: 'Gris clair'),
    (value: 0xFFFFD4CF, name: 'Rouge clair'),
    (value: 0xFFFCDCC2, name: 'Orange clair'),
    (value: 0xFFF8ECB7, name: 'Jaune clair'),
    (value: 0xFFC9EACF, name: 'Vert clair'),
    (value: 0xFFBAEBE8, name: 'Turquoise clair'),
    (value: 0xFFC1E6FD, name: 'Azur clair'),
    (value: 0xFFD8DDFF, name: 'Bleu clair'),
    (value: 0xFFE9D7FA, name: 'Violet clair'),
    (value: 0xFFFCD3E1, name: 'Rose clair'),
  ],
  [
    (value: 0xFFCDD2D9, name: 'Gris moyen'),
    (value: 0xFFFFB7B1, name: 'Rouge moyen'),
    (value: 0xFFF8C396, name: 'Orange moyen'),
    (value: 0xFFEBD886, name: 'Jaune moyen'),
    (value: 0xFFA5DCAF, name: 'Vert moyen'),
    (value: 0xFF87DEDA, name: 'Turquoise moyen'),
    (value: 0xFF95D6FC, name: 'Azur moyen'),
    (value: 0xFFC0C8FF, name: 'Bleu moyen'),
    (value: 0xFFDBBEF7, name: 'Violet moyen'),
    (value: 0xFFFAB5CF, name: 'Rose moyen'),
  ],
  [
    (value: 0xFFAFB5BF, name: 'Gris soutenu'),
    (value: 0xFFF9968F, name: 'Rouge soutenu'),
    (value: 0xFFF0A764, name: 'Orange soutenu'),
    (value: 0xFFDAC148, name: 'Jaune soutenu'),
    (value: 0xFF7BCB8D, name: 'Vert soutenu'),
    (value: 0xFF3BCEC9, name: 'Turquoise soutenu'),
    (value: 0xFF5FC2F7, name: 'Azur soutenu'),
    (value: 0xFFA5AEFF, name: 'Bleu soutenu'),
    (value: 0xFFCBA1F1, name: 'Violet soutenu'),
    (value: 0xFFF295BA, name: 'Rose soutenu'),
  ],
];

/// Two lines of swatches.
const _mostCustomColors = 20;

/// [colors] that [palette] lacks, once each, in their order.
List<int> colorsMissingFrom(
  List<List<NamedColor>> palette,
  Iterable<int> colors,
) {
  final inPalette = {
    for (final tone in palette)
      for (final color in tone) color.value,
  };
  return {
    for (final color in colors)
      if (!inPalette.contains(color)) color,
  }.toList();
}

/// The colors that [colorOf] finds in the styles of the sheet and that
/// [palette] lacks, those the user made: they are offered again. In the order
/// of the columns, then of the rows.
List<int> _customColorsOfSheet(
  Ref ref,
  SheetId sheetId,
  List<List<NamedColor>> palette,
  int? Function(CellStyle style) colorOf,
) {
  final columns =
      ref.watch(columnsProvider(sheetId)).value ?? const <ColumnDef>[];
  final rows = ref.watch(rowsProvider(sheetId)).value ?? const <SheetRow>[];
  final used = <int>{};
  void collect(CellStyle style) {
    final color = colorOf(style);
    // 0 means back to the default color, or no fill.
    if (color != null && color != 0) used.add(color);
  }

  for (final column in columns) {
    collect(column.style);
  }
  for (final row in rows) {
    row.styles.values.forEach(collect);
  }
  return colorsMissingFrom(palette, used).take(_mostCustomColors).toList();
}

final customTextColorsProvider = Provider.family<List<int>, SheetId>(
  (ref, sheetId) => _customColorsOfSheet(
    ref,
    sheetId,
    textColorTones,
    (style) => style.textColor,
  ),
);

final customFillColorsProvider = Provider.family<List<int>, SheetId>(
  (ref, sheetId) => _customColorsOfSheet(
    ref,
    sheetId,
    fillColorTones,
    (style) => style.fillColor,
  ),
);

/// Either "text color" (an A underlined with the color) or "fill color" (a
/// drop).
class ColorButton extends StatelessWidget {
  const ColorButton.text({
    super.key,
    required this.sheetId,
    required this.current,
    required this.onPicked,
  }) : fill = false;

  const ColorButton.fill({
    super.key,
    required this.sheetId,
    required this.current,
    required this.onPicked,
  }) : fill = true;

  final bool fill;

  /// The colors the user made in it are offered again.
  final SheetId sheetId;

  /// `null` means the default color.
  final int? current;

  /// Receives `null` to go back to the default color.
  final ValueChanged<int?> onPicked;

  @override
  Widget build(BuildContext context) {
    final title = fill ? 'Couleur de remplissage' : 'Couleur du texte';
    // The line below the button shows the current color; without a fill, it is
    // white with a gray border.
    final swatch = Container(
      width: 14,
      height: 3,
      decoration: BoxDecoration(
        color: Color(current ?? (fill ? 0xFFFFFFFF : 0xFF1C2026)),
        borderRadius: BorderRadius.circular(1),
        border: fill && current == null
            ? Border.all(color: const Color(0xFF8A919C))
            : null,
      ),
    );
    return Popover(
      width: ColorChoices.width,
      anchorBuilder: (context, toggle, _) => IconBtn(
        tooltip: title,
        onPressed: toggle,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (fill)
              const AppIcon(AppIcons.fill, size: 14)
            else
              const Text(
                'A',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            SizedBox(height: fill ? 2 : 3),
            swatch,
          ],
        ),
      ),
      panelBuilder: (context, close) => Consumer(
        builder: (context, ref, _) => ColorChoices(
          title: title,
          defaultLabel: fill ? 'Aucun remplissage' : 'Couleur par défaut',
          palette: fill ? fillColorTones : textColorTones,
          customColors: ref.watch(
            fill
                ? customFillColorsProvider(sheetId)
                : customTextColorsProvider(sheetId),
          ),
          current: current,
          customColorToStartFrom: fill
              ? _customFillColorToStartFrom
              : _customTextColorToStartFrom,
          onPicked: (color) {
            onPicked(color);
            close();
          },
        ),
      ),
    );
  }
}

/// Saturated enough for the square to show a hue to start from.
const _customTextColorToStartFrom = 0xFF3D4FD6;
const _customFillColorToStartFrom = 0xFFC0C8FF;

/// The content of a panel that picks a color: the default one, the [palette],
/// the [customColors] the user made, and the making of a new one.
class ColorChoices extends StatelessWidget {
  const ColorChoices({
    super.key,
    required this.title,
    required this.defaultLabel,
    required this.palette,
    required this.customColors,
    required this.current,
    required this.customColorToStartFrom,
    required this.onPicked,
  });

  /// Of the panel: ten swatches of 20 px a line, 4 px apart, and the margins.
  static const double width = 268;

  final String title;
  final String defaultLabel;

  /// One line per tone.
  final List<List<NamedColor>> palette;

  /// Those the [palette] lacks, shown under it when there are any.
  final List<int> customColors;

  /// `null` means the default color.
  final int? current;

  /// Shown by the panel that makes a new color when there is no [current]
  /// color.
  final int customColorToStartFrom;

  /// Receives `null` for the default color.
  final ValueChanged<int?> onPicked;

  static const double _swatchGap = 4;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      PanelTitle(title),
      PanelItem(
        label: defaultLabel,
        selected: current == null,
        onTap: () => onPicked(null),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: _swatchGap,
          children: [
            for (final tone in palette)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: _swatchGap,
                children: [for (final color in tone) _swatch(color)],
              ),
          ],
        ),
      ),
      if (customColors.isNotEmpty) ...[
        const PanelTitle('Personnalisées'),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Wrap(
            spacing: _swatchGap,
            runSpacing: _swatchGap,
            children: [
              for (final color in customColors)
                _swatch((value: color, name: '#${hexCodeOf(color)}')),
            ],
          ),
        ),
      ],
      Popover(
        width: width,
        opensBesideEnclosingPanel: true,
        anchorBuilder: (context, toggle, isOpen) => PanelItem(
          key: const Key('custom-color'),
          icon: AppIcons.plus,
          label: 'Couleur personnalisée',
          trailing: AppIcon(
            AppIcons.chevronRight,
            size: 10,
            color: isOpen ? AppColors.accent : AppColors.textMuted,
          ),
          onTap: toggle,
        ),
        // Applying the color ends the choice: both panels close.
        panelBuilder: (context, _) => CustomColorPanel(
          title: 'Couleur personnalisée',
          initialColor: current ?? customColorToStartFrom,
          onApplied: onPicked,
        ),
      ),
    ],
  );

  Widget _swatch(NamedColor color) => _Swatch(
    color: color,
    selected: current == color.value,
    onTap: () => onPicked(color.value),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final NamedColor color;
  final bool selected;
  final VoidCallback onTap;

  static const double size = 20;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(4);
    return Tooltip(
      message: color.name,
      child: Semantics(
        button: true,
        selected: selected,
        label: color.name,
        excludeSemantics: true,
        child: AppInkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Color(color.value),
              borderRadius: radius,
              border: Border.all(
                color: selected ? AppColors.accent : AppColors.headerLine,
                width: selected ? 2 : 1,
              ),
            ),
            child: selected
                ? AppIcon(
                    AppIcons.check,
                    size: 12,
                    color: textColorOn(Color(color.value)),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
