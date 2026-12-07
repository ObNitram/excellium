import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../grid/grid_providers.dart';
import '../grid/quantity_unit_ui.dart';
import '../views/view_providers.dart';

/// Gives [unit] to [columns], in one step. The values of a column follow it,
/// and so does its filter in the current view, when its previous unit converts
/// to it; otherwise the numbers stay as they are. [columns] all belong to the
/// same sheet.
Future<void> chooseQuantityUnit(
  BuildContext context,
  List<ColumnDef> columns,
  QuantityUnit unit,
) async {
  if (columns.isEmpty) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final previousUnits = await container
      .read(workbookServiceProvider)
      .setColumnsQuantityUnit(columns, unit);
  convertQuantityFiltersOfView(
    container,
    columns.first.sheetId,
    previousUnits,
    unit,
  );
}

/// The filters of the current view follow the columns from their
/// [previousUnits] to [unit], when those convert to it.
void convertQuantityFiltersOfView(
  ProviderContainer container,
  SheetId sheetId,
  Map<ColumnId, QuantityUnit?> previousUnits,
  QuantityUnit unit,
) {
  final view = container.read(viewSpecProvider(sheetId).notifier);
  for (final MapEntry(key: columnId, value: previous)
      in previousUnits.entries) {
    if (previous == null || previous == unit || !previous.convertsTo(unit)) {
      continue;
    }
    view.convertQuantityFilter(columnId, previous, unit);
  }
}

/// The unit [columns] share, or `null` if they have different ones. A column
/// that is not a Quantity column yet has none: it may remember the unit it had
/// the last time it was one.
QuantityUnit? _sharedUnit(Iterable<ColumnDef> columns) {
  final units = {
    for (final column in columns)
      column.type == ColumnType.quantity ? column.quantityUnit : null,
  };
  return units.length == 1 ? units.single : null;
}

/// Wide enough for the common units of a dimension to hold on one line.
const double quantityUnitPanelWidth = 360;

/// Shows the unit of the column next to the number being typed, and opens
/// [QuantityUnitPicker] to change it.
class QuantityUnitButton extends StatelessWidget {
  const QuantityUnitButton({super.key, required this.column});

  final ColumnDef column;

  @override
  Widget build(BuildContext context) => Popover(
    width: quantityUnitPanelWidth,
    anchorBuilder: (context, toggle, _) => DropButton(
      key: const Key('quantity-unit-button'),
      tooltip: 'Changer l\'unité de la colonne',
      label: column.quantityUnit?.symbol ?? 'Unité',
      color: column.quantityUnit == null ? AppColors.textMuted : AppColors.text,
      onPressed: toggle,
    ),
    panelBuilder: (context, close) =>
        QuantityUnitPanel(columns: [column], close: close),
  );
}

class QuantityUnitPanel extends StatelessWidget {
  const QuantityUnitPanel({
    super.key,
    required this.columns,
    required this.close,
    this.onPick,
  });

  /// The picked unit applies to all of them.
  final List<ColumnDef> columns;
  final VoidCallback close;

  /// See [QuantityUnitPicker.onPick].
  final void Function(List<ColumnDef> columns, QuantityUnit unit)? onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      PanelTitle(
        columns.length > 1 ? 'Unité des colonnes' : 'Unité de la colonne',
      ),
      QuantityUnitPicker(columns: columns, onPicked: close, onPick: onPick),
    ],
  );
}

/// One section per dimension, separated by a line: its common units, and
/// "Autres" to unfold the rest. The current unit is in the accent color.
class QuantityUnitPicker extends ConsumerStatefulWidget {
  const QuantityUnitPicker({
    super.key,
    required this.columns,
    this.onPicked,
    this.onPick,
  });

  /// The picked unit applies to all of them. Their shared unit, if they have
  /// one, shows as picked.
  final List<ColumnDef> columns;

  /// Called once a unit is picked, to close the panel.
  final VoidCallback? onPicked;

  /// What picking a unit does, in place of [chooseQuantityUnit] followed by
  /// [onPicked]; it receives the columns as they are now.
  final void Function(List<ColumnDef> columns, QuantityUnit unit)? onPick;

  @override
  ConsumerState<QuantityUnitPicker> createState() => _QuantityUnitPickerState();
}

class _QuantityUnitPickerState extends ConsumerState<QuantityUnitPicker> {
  /// The dimensions whose other units are shown. That of the unit of the
  /// column is, when that unit is not a common one: it shows as picked.
  late final Set<QuantityDimension> _unfoldedDimensions = {
    if (_sharedUnit(widget.columns) case final unit? when !unit.isCommon)
      unit.dimension,
  };

  final _sectionOfCurrentUnit = GlobalKey();

  @override
  void initState() {
    super.initState();
    // The panel scrolls: the current unit may be far down the list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final section = _sectionOfCurrentUnit.currentContext;
      if (section == null || !section.mounted) return;
      Scrollable.ensureVisible(
        section,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  /// The columns as they are now: [widget.columns] may be those the panel was
  /// opened with.
  List<ColumnDef> _currentColumns() {
    final stored = {
      for (final column
          in ref.watch(columnsProvider(widget.columns.first.sheetId)).value ??
              const <ColumnDef>[])
        column.id: column,
    };
    return [for (final column in widget.columns) stored[column.id] ?? column];
  }

  Future<void> _pick(List<ColumnDef> columns, QuantityUnit unit) async {
    if (widget.onPick case final onPick?) return onPick(columns, unit);
    // The container outlives the panel, which the pick closes.
    final pick = chooseQuantityUnit(context, columns, unit);
    widget.onPicked?.call();
    await pick;
  }

  @override
  Widget build(BuildContext context) {
    final columns = _currentColumns();
    final currentUnit = _sharedUnit(columns);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, dimension) in QuantityDimension.values.indexed) ...[
          if (index > 0) const PanelDivider(),
          _DimensionSection(
            key: dimension == currentUnit?.dimension
                ? _sectionOfCurrentUnit
                : null,
            dimension: dimension,
            currentUnit: currentUnit,
            unfolded: _unfoldedDimensions.contains(dimension),
            onUnfold: (unfolded) => setState(
              () => unfolded
                  ? _unfoldedDimensions.add(dimension)
                  : _unfoldedDimensions.remove(dimension),
            ),
            onPick: (unit) => _pick(columns, unit),
          ),
        ],
        const PanelDivider(),
        PanelNote(_help(currentUnit, severalColumns: columns.length > 1)),
      ],
    );
  }

  static String _help(QuantityUnit? unit, {required bool severalColumns}) {
    if (unit == null) {
      return severalColumns
          ? 'Les colonnes rangent et affichent leurs valeurs dans l\'unité '
                'choisie.'
          : 'La colonne range et affiche ses valeurs dans l\'unité choisie.';
    }
    if (!unit.convertsTo(unit.anotherOfItsDimension)) {
      return 'Les unités ${unit.dimension.unitOfPhrase} ne se convertissent '
          'pas : changer d\'unité garde les nombres tels quels.';
    }
    return 'Une saisie dans une autre unité ${unit.dimension.unitOfPhrase} '
        'est convertie en ${unit.symbol}. Changer d\'unité convertit les '
        'valeurs, sauf vers une autre grandeur : les nombres restent alors '
        'tels quels.';
  }
}

class _DimensionSection extends StatelessWidget {
  const _DimensionSection({
    super.key,
    required this.dimension,
    required this.currentUnit,
    required this.unfolded,
    required this.onUnfold,
    required this.onPick,
  });

  final QuantityDimension dimension;
  final QuantityUnit? currentUnit;
  final bool unfolded;
  final ValueChanged<bool> onUnfold;
  final ValueChanged<QuantityUnit> onPick;

  @override
  Widget build(BuildContext context) {
    final units = dimension.units;
    final hasOtherUnits = units.any((unit) => !unit.isCommon);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dimension.label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSubtle,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final unit in units)
                if (unfolded || unit.isCommon)
                  _UnitChip(
                    key: Key('quantity-unit-${unit.name}'),
                    unit: unit,
                    selected: unit == currentUnit,
                    onTap: () => onPick(unit),
                  ),
              if (hasOtherUnits)
                _OtherUnitsToggle(
                  key: Key('quantity-other-units-${dimension.name}'),
                  unfolded: unfolded,
                  onTap: () => onUnfold(!unfolded),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UnitChip extends StatelessWidget {
  const _UnitChip({
    super.key,
    required this.unit,
    required this.selected,
    required this.onTap,
  });

  final QuantityUnit unit;
  final bool selected;
  final VoidCallback onTap;

  static final _shape = BorderRadius.circular(7);

  @override
  Widget build(BuildContext context) => Tooltip(
    message: unit.fullName,
    child: Semantics(
      button: true,
      selected: selected,
      label: unit.fullName,
      child: Material(
        color: selected ? AppColors.accentTint : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: _shape,
          // The picked unit stands out by its fill alone.
          side: BorderSide(
            color: selected ? AppColors.accentTint : AppColors.headerLine,
          ),
        ),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: _shape,
          child: Container(
            height: 30,
            constraints: const BoxConstraints(minWidth: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              widthFactor: 1,
              child: Text(
                unit.symbol,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  color: selected ? AppColors.accent : AppColors.text,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// "Autres" unfolds the units of the dimension that are not common ones,
/// "Moins" folds them back.
class _OtherUnitsToggle extends StatelessWidget {
  const _OtherUnitsToggle({
    super.key,
    required this.unfolded,
    required this.onTap,
  });

  final bool unfolded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: unfolded,
    child: AppInkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              unfolded ? 'Moins' : 'Autres',
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(width: 6),
            AppIcon(
              AppIcons.chevronDown,
              size: 10,
              color: AppColors.textMuted,
              turns: unfolded ? 2 : 0,
            ),
          ],
        ),
      ),
    ),
  );
}
