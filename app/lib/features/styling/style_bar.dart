import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../../shared/segmented.dart';
import '../../shared/workbook_fields.dart';
import '../files/save_workbook_button.dart';
import '../formulas/formula_text.dart';
import '../grid/calc_pane.dart' show calcRowCount;
import '../grid/grid_providers.dart';
import '../history/undo_history_button.dart';
import 'colors.dart';
import 'style_settings.dart';

/// In the order of the mockup, after the save button of a computer: undo and
/// redo, zoom, display of the type, number format, font and size, bold, italic,
/// underline and text color, fill and borders, alignment and wrapping,
/// functions.
///
/// The settings apply to the selection: the whole column if it is selected,
/// otherwise the cell. Only those that make sense for the type of the column
/// are displayed.
class StyleBar extends ConsumerWidget {
  const StyleBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final column = ref.watch(selectedColumnProvider);
    final cell = ref.watch(selectedCellProvider);
    final selection = ref.watch(selectionProvider);
    final hasTarget =
        column != null && !(selection is CellSelected && cell == null);

    return LinedBox(
      // 32 px of buttons, 6 px of padding above and below, 1 px of border: the
      // bar has the same height empty or filled.
      constraints: const BoxConstraints(minHeight: AppSizes.control + 13),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: AppColors.surface,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      alignment: Alignment.centerLeft,
      // Setting the style does not interrupt the input: for a field of the
      // workbook, a click in the bar is not a click elsewhere.
      child: TextFieldTapRegion(
        child: Listener(
          onPointerDown: (_) => WorkbookFields.releaseOthers(),
          child: _Groups([
            if (!kIsWeb) const SaveWorkbookButton(),
            const _History(),
            const _ZoomButton(),
            if (hasTarget)
              ..._Controls(column: column, row: cell?.row).groups(context, ref)
            else
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Sélectionnez une cellule ou une colonne pour régler son style.',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Groups of buttons separated by a vertical line, as in the mockup.
class _Groups extends StatelessWidget {
  const _Groups(this.groups);

  final List<Widget> groups;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (index, group) in groups.indexed) ...[
        if (index > 0) const VSeparator(),
        group,
      ],
    ],
  );
}

class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state =
        ref.watch(undoStateProvider).value ?? (canUndo: false, canRedo: false);
    final service = ref.read(workbookServiceProvider);
    return _Buttons([
      IconBtn(
        tooltip: 'Annuler (Ctrl+Z)',
        icon: AppIcons.undo,
        onPressed: state.canUndo ? service.undo : null,
      ),
      IconBtn(
        tooltip: 'Rétablir (Ctrl+Y)',
        icon: AppIcons.redo,
        onPressed: state.canRedo ? service.redo : null,
      ),
      const UndoHistoryButton(),
    ]);
  }
}

class _ZoomButton extends ConsumerWidget {
  const _ZoomButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final zoom = ref.watch(zoomProvider);
    return Popover(
      width: 160,
      anchorBuilder: (context, toggle, _) => DropButton(
        tooltip: 'Zoom',
        label: zoomLabel(zoom),
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final level in Zoom.levels)
            PanelItem(
              label: zoomLabel(level),
              selected: level == zoom,
              onTap: () {
                ref.read(zoomProvider.notifier).set(level);
                close();
              },
            ),
        ],
      ),
    );
  }
}

/// "125 %"
String zoomLabel(double zoom) => '${(zoom * 100).round()} %';

String fontLabel(CellFont font) => switch (font) {
  CellFont.sans => 'Inter',
  CellFont.serif => 'Liberation Serif',
  CellFont.mono => 'JetBrains Mono',
};

String fontFamily(CellFont font) => switch (font) {
  CellFont.sans => AppFonts.sans,
  CellFont.serif => AppFonts.serif,
  CellFont.mono => AppFonts.mono,
};

class _Controls {
  _Controls({required this.column, required this.row});

  final ColumnDef column;

  /// `null` when the whole column is selected.
  final SheetRow? row;

  List<Widget> groups(BuildContext context, WidgetRef ref) {
    final service = ref.read(workbookServiceProvider);
    final settings = StyleSettings.watch(ref, column, row);
    final style = settings.style;
    void apply(CellStyle patch) {
      final target = row;
      if (target == null) {
        service.styleColumn(column, patch);
      } else {
        service.styleCell(target, column, patch);
      }
    }

    return [
      if (settings.choosesPercentDisplay)
        _Labelled(
          label: 'Affichage',
          child: Segmented<PercentDisplay>(
            selected: style.percentDisplay,
            onSelected: (value) => apply(CellStyle(percentDisplay: value)),
            options: const [
              (
                value: PercentDisplay.value,
                label: 'Valeur',
                icon: AppIcons.percent,
              ),
              (
                value: PercentDisplay.bar,
                label: 'Barre de progression',
                icon: AppIcons.progressBar,
              ),
            ],
          ),
        ),
      if (settings.choosesBoolDisplay)
        _Labelled(
          label: 'Affichage',
          child: Segmented<BoolDisplay>(
            selected: style.boolDisplay,
            onSelected: (value) => apply(CellStyle(boolDisplay: value)),
            options: const [
              (
                value: BoolDisplay.checkbox,
                label: 'Case à cocher',
                icon: AppIcons.boolean,
              ),
              (
                value: BoolDisplay.toggle,
                label: 'Interrupteur',
                icon: AppIcons.toggle,
              ),
              (
                value: BoolDisplay.text,
                label: 'Vrai / Faux',
                icon: AppIcons.text,
              ),
            ],
          ),
        ),
      if (settings.choosesDurationParts)
        _Labelled(
          label: 'Affichage',
          child: _DurationPartButtons(
            display: style.durationDisplay,
            apply: apply,
          ),
        ),
      if (settings.choosesDecimals)
        _Buttons([
          if (settings.choosesNumberFormat) ...[
            IconBtn(
              tooltip: 'Format monétaire',
              on: style.numberFormat == NumberDisplay.currency,
              onPressed: () => apply(
                CellStyle(
                  numberFormat: style.numberFormat == NumberDisplay.currency
                      ? NumberDisplay.automatic
                      : NumberDisplay.currency,
                ),
              ),
              child: const Text('€', style: TextStyle(fontSize: 14)),
            ),
            // Turns the column into a Percent column: a Formula column keeps
            // its type, its formula decides whether it gives a percentage.
            IconBtn(
              tooltip: 'Format pourcentage (toute la colonne)',
              onPressed: column.type == ColumnType.number
                  ? () => service.changeColumnType(column, ColumnType.percent)
                  : null,
              child: const Text('%', style: TextStyle(fontSize: 14)),
            ),
          ],
          IconBtn(
            tooltip: 'Réduire les décimales',
            onPressed: () => apply(
              CellStyle(
                decimals: (_displayedDecimals(ref, style) - 1).clamp(
                  0,
                  CellStyle.maxDecimals,
                ),
              ),
            ),
            child: const Text(
              ',0',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
          IconBtn(
            tooltip: 'Ajouter des décimales',
            onPressed: () => apply(
              CellStyle(
                decimals: (_displayedDecimals(ref, style) + 1).clamp(
                  0,
                  CellStyle.maxDecimals,
                ),
              ),
            ),
            child: const Text(
              ',00',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
          if (settings.choosesNumberFormat)
            _NumberFormats(style: style, apply: apply),
        ]),
      if (settings.choosesTextStyle) ...[
        _Buttons([
          _FontButton(style: style, apply: apply),
          _SizeButton(style: style, apply: apply),
        ]),
        _Buttons([
          IconBtn(
            tooltip: 'Gras',
            on: style.bold,
            onPressed: () => apply(CellStyle(bold: !style.bold)),
            child: const Text(
              'G',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          IconBtn(
            tooltip: 'Italique',
            on: style.italic,
            onPressed: () => apply(CellStyle(italic: !style.italic)),
            child: const Text(
              'I',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
          IconBtn(
            tooltip: 'Souligné',
            on: style.underline,
            onPressed: () => apply(CellStyle(underline: !style.underline)),
            child: const Text(
              'S',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
          ColorButton.text(
            sheetId: column.sheetId,
            current: style.textColor,
            onPicked: (color) => apply(CellStyle(textColor: color ?? 0)),
          ),
        ]),
      ],
      _Buttons([
        ColorButton.fill(
          sheetId: column.sheetId,
          current: style.fillColor,
          onPicked: (color) => apply(CellStyle(fillColor: color ?? 0)),
        ),
        _BorderButton(style: style, apply: apply),
      ]),
      _Buttons([
        IconBtn(
          tooltip: 'Aligner à gauche',
          icon: AppIcons.alignLeft,
          on: style.align == TextAlignment.left,
          onPressed: () => apply(const CellStyle(align: TextAlignment.left)),
        ),
        IconBtn(
          tooltip: 'Centrer',
          icon: AppIcons.alignCenter,
          on: style.align == TextAlignment.center,
          onPressed: () => apply(const CellStyle(align: TextAlignment.center)),
        ),
        IconBtn(
          tooltip: 'Aligner à droite',
          icon: AppIcons.alignRight,
          on: style.align == TextAlignment.right,
          onPressed: () => apply(const CellStyle(align: TextAlignment.right)),
        ),
        if (settings.choosesWrap)
          IconBtn(
            tooltip: 'Retour à la ligne automatique',
            icon: AppIcons.wrap,
            on: style.wrap,
            onPressed: () => apply(CellStyle(wrap: !style.wrap)),
          ),
      ]),
      if (settings.choosesNumberFormat) _FunctionsButton(column: column),
    ];
  }

  /// The chosen decimals, or else those of the most precise value (of the cell,
  /// or of the whole column).
  int _displayedDecimals(WidgetRef ref, ResolvedStyle style) {
    if (style.decimals case final fixed?) return fixed;
    final rows = row == null
        ? ref.read(rowsProvider(column.sheetId)).value ?? const <SheetRow>[]
        : [row!];
    final formulas = ref.read(sheetFormulasProvider(column.sheetId));
    // A computed value counts as it is shown, rounded.
    CellValue? displayedValue(SheetRow candidate) =>
        column.type == ColumnType.formula
        ? computedCell(formulas, column, candidate)?.value
        : candidate[column.id];
    var most = 0;
    for (final candidate in rows) {
      if (displayedValue(candidate) case NumberValue(:final number)) {
        final text = formatNumber(number);
        final comma = text.indexOf(',');
        if (comma >= 0 && text.length - comma - 1 > most) {
          most = text.length - comma - 1;
        }
      }
    }
    return most;
  }
}

/// One button per part of a duration, from the days to the seconds. A click
/// goes from "shown when not zero" to "always shown", marked with a lock, then
/// to "hidden", and back; the last part shown is never hidden.
class _DurationPartButtons extends StatelessWidget {
  const _DurationPartButtons({required this.display, required this.apply});

  final DurationDisplay display;
  final ValueChanged<CellStyle> apply;

  @override
  Widget build(BuildContext context) {
    final shownPartCount = DurationPart.values
        .where((part) => display.of(part) != DurationPartDisplay.hidden)
        .length;
    return _Buttons([
      for (final part in DurationPart.values)
        _button(part, canHide: shownPartCount > 1),
    ]);
  }

  Widget _button(DurationPart part, {required bool canHide}) {
    final current = display.of(part);
    final next = switch (current) {
      DurationPartDisplay.whenNotZero => DurationPartDisplay.always,
      DurationPartDisplay.always =>
        canHide ? DurationPartDisplay.hidden : DurationPartDisplay.whenNotZero,
      DurationPartDisplay.hidden => DurationPartDisplay.whenNotZero,
    };
    // Wide enough for `min` followed by the lock.
    return IconBtn(
      tooltip: _durationPartTooltip(part, current),
      on: current != DurationPartDisplay.hidden,
      width: 42,
      onPressed: () =>
          apply(CellStyle(durationDisplay: display.withPart(part, next))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            durationPartSymbol(part),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          ),
          if (current == DurationPartDisplay.always) ...[
            const SizedBox(width: 2),
            const AppIcon(AppIcons.lock, size: 11, color: AppColors.accent),
          ],
        ],
      ),
    );
  }
}

String _durationPartTooltip(DurationPart part, DurationPartDisplay display) {
  final (name, feminine) = switch (part) {
    DurationPart.days => ('Jours', false),
    DurationPart.hours => ('Heures', true),
    DurationPart.minutes => ('Minutes', true),
    DurationPart.seconds => ('Secondes', true),
  };
  final agreement = feminine ? 'es' : 's';
  return switch (display) {
    DurationPartDisplay.whenNotZero =>
      '$name : affiché$agreement ${feminine ? 'si elles' : 's\'ils'} ne sont '
          'pas nul${feminine ? 'les' : 's'}',
    DurationPartDisplay.always => '$name : toujours affiché$agreement',
    DurationPartDisplay.hidden =>
      part == DurationPart.seconds
          ? '$name : masquées'
          : '$name : masqué$agreement, compté$agreement dans l\'unité '
                'affichée suivante',
  };
}

/// Buttons of the same group.
class _Buttons extends StatelessWidget {
  const _Buttons(this.buttons);

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, button) in buttons.indexed) ...[
        if (index > 0) const SizedBox(width: 2),
        button,
      ],
    ],
  );
}

class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: AppColors.textSubtle),
        ),
        const SizedBox(width: 8),
        child,
      ],
    );
  }
}

/// Each font is written in its own font.
class _FontButton extends StatelessWidget {
  const _FontButton({required this.style, required this.apply});

  final ResolvedStyle style;
  final ValueChanged<CellStyle> apply;

  @override
  Widget build(BuildContext context) {
    return Popover(
      width: 220,
      anchorBuilder: (context, toggle, _) => DropButton(
        tooltip: 'Police',
        label: fontLabel(style.font),
        width: 104,
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const PanelTitle('Police'),
          for (final font in CellFont.values)
            _FontItem(
              font: font,
              selected: font == style.font,
              onTap: () {
                apply(CellStyle(font: font));
                close();
              },
            ),
        ],
      ),
    );
  }
}

class _FontItem extends StatelessWidget {
  const _FontItem({
    required this.font,
    required this.selected,
    required this.onTap,
  });

  final CellFont font;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.text;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.accentTint : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    fontLabel(font),
                    style: TextStyle(
                      fontFamily: fontFamily(font),
                      fontSize: 14,
                      color: color,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (selected) AppIcon(AppIcons.check, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// In points.
class _SizeButton extends StatelessWidget {
  const _SizeButton({required this.style, required this.apply});

  final ResolvedStyle style;
  final ValueChanged<CellStyle> apply;

  @override
  Widget build(BuildContext context) {
    return Popover(
      width: 120,
      anchorBuilder: (context, toggle, _) => DropButton(
        tooltip: 'Taille de police',
        label: '${style.fontSize}',
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final size in CellStyle.fontSizes)
            PanelItem(
              label: '$size',
              height: 32,
              selected: size == style.fontSize,
              onTap: () {
                apply(CellStyle(fontSize: size));
                close();
              },
            ),
        ],
      ),
    );
  }
}

class _NumberFormats extends StatelessWidget {
  const _NumberFormats({required this.style, required this.apply});

  final ResolvedStyle style;
  final ValueChanged<CellStyle> apply;

  @override
  Widget build(BuildContext context) {
    final automatic =
        style.numberFormat == NumberDisplay.automatic && style.decimals == null;
    final fixed =
        style.numberFormat == NumberDisplay.automatic && style.decimals == 2;
    final currency =
        style.numberFormat == NumberDisplay.currency && style.decimals == 2;
    Widget sample(String text) => Text(
      text,
      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
    );
    return Popover(
      width: 260,
      anchorBuilder: (context, toggle, _) => DropButton(
        tooltip: 'Autres formats de nombre',
        label: '123',
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const PanelTitle('Format du nombre'),
          PanelItem(
            label: 'Automatique',
            selected: automatic,
            trailing: automatic ? null : sample('1234,5'),
            onTap: () {
              apply(
                const CellStyle(
                  numberFormat: NumberDisplay.automatic,
                  decimals: -1,
                ),
              );
              close();
            },
          ),
          PanelItem(
            label: 'Nombre',
            selected: fixed,
            trailing: fixed ? null : sample('1 234,50'),
            onTap: () {
              apply(
                const CellStyle(
                  numberFormat: NumberDisplay.automatic,
                  decimals: 2,
                ),
              );
              close();
            },
          ),
          PanelItem(
            label: 'Monétaire',
            selected: currency,
            trailing: currency ? null : sample('1 234,50 €'),
            onTap: () {
              apply(
                const CellStyle(
                  numberFormat: NumberDisplay.currency,
                  decimals: 2,
                ),
              );
              close();
            },
          ),
        ],
      ),
    );
  }
}

class _BorderButton extends StatelessWidget {
  const _BorderButton({required this.style, required this.apply});

  final ResolvedStyle style;
  final ValueChanged<CellStyle> apply;

  @override
  Widget build(BuildContext context) {
    return Popover(
      width: 220,
      anchorBuilder: (context, toggle, _) => IconBtn(
        tooltip: 'Bordures',
        icon: AppIcons.borders,
        on: style.border != CellBorder.none,
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const PanelTitle('Bordures'),
          for (final (border, label, icon) in const [
            (CellBorder.none, 'Aucune bordure', AppIcons.borderNone),
            (CellBorder.bottom, 'Bordure du bas', AppIcons.borderBottom),
            (CellBorder.box, 'Encadrer', AppIcons.borderBox),
          ])
            PanelItem(
              icon: icon,
              label: label,
              selected: border == style.border,
              onTap: () {
                apply(CellStyle(border: border));
                close();
              },
            ),
        ],
      ),
    );
  }
}

/// Σ: adds below the column a calc cell with the chosen function.
class _FunctionsButton extends ConsumerWidget {
  const _FunctionsButton({required this.column});

  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final functions = [
      for (final function in ref.watch(formulaEngineProvider).functions)
        if (function.kind == FormulaFunctionKind.column) function,
    ];
    return Popover(
      width: 240,
      anchorBuilder: (context, toggle, _) => IconBtn(
        tooltip: 'Fonctions',
        onPressed: toggle,
        child: const Text(
          'Σ',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
      panelBuilder: (context, close) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const PanelTitle('Calculer sous la colonne'),
          for (final function in functions)
            PanelItem(
              label: function.name,
              trailing: Text(
                '=${function.name}(${formulaReference(column)})',
                style: AppText.mono.copyWith(color: AppColors.textMuted),
              ),
              onTap: () async {
                close();
                await _insertInFirstFreeCalcCell(ref, function.name);
              },
            ),
        ],
      ),
    );
  }

  /// Also selects the calc cell, unfolding the calc pane.
  Future<void> _insertInFirstFreeCalcCell(
    WidgetRef ref,
    String function,
  ) async {
    var index = 0;
    while (index < calcRowCount - 1 &&
        (column.calcCells[index] ?? '').trim().isNotEmpty) {
      index++;
    }
    await ref
        .read(workbookServiceProvider)
        .setCalcCell(column, index, '=$function(${formulaReference(column)})');
    ref.read(calcPaneProvider.notifier).show();
    ref.read(selectionProvider.notifier).selectCalcCell(index, column.id);
  }
}
