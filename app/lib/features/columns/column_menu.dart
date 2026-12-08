import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/popover.dart';
import '../../shared/segmented.dart';
import '../../shared/providers.dart';
import '../constraints/column_constraints_panel.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'change_column_type.dart';
import 'column_filter_editor.dart';
import 'delete_column.dart';
import 'quantity_unit_editor.dart';

class ColumnMenu extends ConsumerStatefulWidget {
  const ColumnMenu({
    super.key,
    required this.column,
    required this.close,
    required this.onRename,
  });

  final ColumnDef column;
  final VoidCallback close;
  final VoidCallback onRename;

  @override
  ConsumerState<ColumnMenu> createState() => _ColumnMenuState();
}

class _ColumnMenuState extends ConsumerState<ColumnMenu> {
  int _filterReset = 0;

  /// Only what applies to several columns at once.
  Widget _menuOfSelectedColumns(List<ColumnDef> columns) {
    final sheetId = columns.first.sheetId;
    final view = ref.read(viewSpecProvider(sheetId).notifier);
    final columnCount = ref.watch(columnsProvider(sheetId)).value?.length ?? 1;
    final types = {for (final column in columns) column.type};
    // "Quantité (m)" when they share the unit too.
    final typeLabels = {
      for (final column in columns) watchedColumnTypeLabel(ref, column),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Action(
          icon: AppIcons.hide,
          label: 'Masquer les ${columns.length} colonnes',
          onTap: () {
            // Columns out of sight must not stay selected: Édition › Supprimer
            // would delete them.
            ref.read(selectionProvider.notifier).clear();
            for (final column in columns) {
              view.setHidden(column.id, hidden: true);
            }
            widget.close();
          },
        ),
        const PanelDivider(),
        _ColumnTypeItem(
          columns: columns,
          icon: types.length == 1 ? types.single.icon : AppIcons.columns,
          labelPrefix: 'Type des colonnes : ',
          label: switch ((types, typeLabels)) {
            (_, Set(length: 1)) => typeLabels.single,
            (Set(length: 1), _) => types.single.label,
            _ => 'Plusieurs types',
          },
          closeMenu: widget.close,
        ),
        const PanelDivider(),
        _Action(
          icon: AppIcons.delete,
          label: 'Supprimer les ${columns.length} colonnes',
          danger: true,
          // A sheet always keeps at least one column.
          onTap: columnCount > columns.length
              ? () {
                  widget.close();
                  deleteColumns(context, columns);
                }
              : null,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final column = widget.column;
    // The menu of one of several selected columns acts on them all.
    final selectedColumns = ref.watch(selectedWholeColumnsProvider);
    if (selectedColumns.length > 1 &&
        selectedColumns.any((selected) => selected.id == column.id)) {
      return _menuOfSelectedColumns(selectedColumns);
    }
    final sheetId = column.sheetId;
    final spec = ref.watch(viewSpecProvider(sheetId));
    final view = ref.read(viewSpecProvider(sheetId).notifier);
    final sort = spec.query.sort;
    final sortedHere = sort?.columnId == column.id;
    final filterOn = spec.query.activeFilters.containsKey(column.id);
    final columnCount = ref.watch(columnsProvider(sheetId)).value?.length ?? 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Trier'),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: _SortButton(
                  label: 'Croissant',
                  icon: AppIcons.sortAscending,
                  selected: sortedHere && sort!.ascending,
                  onTap: () => view.toggleSort(column.id, ascending: true),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _SortButton(
                  label: 'Décroissant',
                  icon: AppIcons.sortDescending,
                  selected: sortedHere && !sort!.ascending,
                  onTap: () => view.toggleSort(column.id, ascending: false),
                ),
              ),
            ],
          ),
        ),
        PanelTitle(
          'Filtrer',
          trailing: filterOn
              ? PanelAction(
                  label: 'Effacer',
                  onPressed: () {
                    view.setFilter(column.id, null);
                    setState(() => _filterReset++);
                  },
                )
              : null,
        ),
        // "Effacer" changes the key to empty the fields. The key does not
        // depend on the state of the filter: otherwise the field would be
        // recreated, and would lose focus, on the first character typed.
        KeyedSubtree(
          key: ValueKey('filter-${column.id.value}-$_filterReset'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: ColumnFilterEditor(column: column),
          ),
        ),
        const PanelDivider(),
        _Action(
          icon: AppIcons.rename,
          label: 'Renommer',
          onTap: () {
            widget.close();
            widget.onRename();
          },
        ),
        _Action(
          icon: AppIcons.hide,
          label: 'Masquer la colonne',
          onTap: () {
            view.setHidden(column.id, hidden: true);
            widget.close();
          },
        ),
        if (canGroupBy(column.type))
          spec.groupBy == column.id
              ? _Action(
                  icon: AppIcons.group,
                  label: 'Ne plus regrouper',
                  on: true,
                  onTap: () {
                    view.setGroupBy(null);
                    widget.close();
                  },
                )
              : _Action(
                  icon: AppIcons.group,
                  label: 'Regrouper par cette colonne',
                  onTap: () {
                    view.setGroupBy(column.id);
                    widget.close();
                  },
                ),
        if (isLayoutKeyCandidate(LayoutKind.kanban, column))
          _Action(
            icon: AppIcons.kanban,
            label: 'Utiliser comme vue Kanban',
            onTap: () {
              view.setLayout(ViewLayout.kanban(column.id));
              widget.close();
            },
          ),
        if (column.type.placesRowsOnCalendar)
          _Action(
            icon: AppIcons.calendar,
            label: 'Utiliser comme vue Calendrier',
            onTap: () {
              view.setLayout(ViewLayout.calendar(column.id));
              widget.close();
            },
          ),
        if (column.type.placesRowsOnCalendar)
          _Action(
            icon: AppIcons.timeline,
            label: 'Utiliser comme vue Chronologie',
            onTap: () {
              view.setLayout(ViewLayout.timeline(column.id));
              widget.close();
            },
          ),
        const PanelDivider(),
        _ColumnTypeItem(
          columns: [column],
          icon: column.type.icon,
          labelPrefix: 'Type : ',
          label: watchedColumnTypeLabel(ref, column),
          closeMenu: widget.close,
        ),
        if (column.type.acceptsConstraints) _ConstraintsItem(column: column),
        const PanelDivider(),
        _Action(
          icon: AppIcons.delete,
          label: 'Supprimer la colonne',
          danger: true,
          // A sheet always has at least one column.
          onTap: columnCount > 1
              ? () {
                  widget.close();
                  deleteColumns(context, [column]);
                }
              : null,
        ),
      ],
    );
  }
}

const double columnTypePanelWidth = 288;

/// Shared by the menu of the header and the edit bar.
class ColumnTypePanel extends StatelessWidget {
  const ColumnTypePanel({
    super.key,
    required this.columns,
    required this.close,
    this.before,
    this.after,
  });

  /// See [ColumnTypeList].
  final List<ColumnDef> columns;
  final VoidCallback close;
  final Future<void> Function()? before;
  final VoidCallback? after;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      PanelTitle(
        columns.length > 1 ? 'Type des colonnes' : 'Type de la colonne',
      ),
      ColumnTypeList(
        columns: columns,
        close: close,
        before: before,
        after: after,
      ),
    ],
  );
}

/// Picking a type applies it to all of [columns]; the type they share, if they
/// have one, shows as picked.
class ColumnTypeList extends ConsumerStatefulWidget {
  const ColumnTypeList({
    super.key,
    required this.columns,
    required this.close,
    this.before,
    this.after,
  });

  /// All belong to the same sheet.
  final List<ColumnDef> columns;
  final VoidCallback close;

  /// Called right before the type changes.
  final Future<void> Function()? before;

  /// Called once the type has changed and the panel is closed.
  final VoidCallback? after;

  @override
  ConsumerState<ColumnTypeList> createState() => _ColumnTypeListState();
}

class _ColumnTypeListState extends ConsumerState<ColumnTypeList> {
  /// The type all of [ColumnTypeList.columns] have, or `null` if they differ.
  ColumnType? get _sharedType {
    final types = {for (final column in widget.columns) column.type};
    return types.length == 1 ? types.single : null;
  }

  Future<void> _choose(ColumnType type) async {
    final selection = ref.read(selectionProvider.notifier);
    if (type != _sharedType) {
      await widget.before?.call();
      if (!mounted) return;
      final changed = await changeColumnsTypeAfterConfirmingLostValues(
        context,
        widget.columns,
        type,
      );
      // The list stays open: another type can be picked.
      if (!changed) return;
    }
    // A formula is entered in the edit bar: a single column gets selected so
    // that it can be written right away. Several columns each get their own
    // formula later.
    if (type == ColumnType.formula) {
      if (widget.columns case [final column]) selection.selectColumn(column.id);
    }
    widget.close();
    widget.after?.call();
  }

  /// The columns become Quantity columns only now, in the picked [unit]:
  /// before, the values that would be lost depend on it.
  Future<void> _chooseQuantityUnit(
    List<ColumnDef> columns,
    QuantityUnit unit,
    VoidCallback closeUnits,
  ) async {
    void closeBothPanels() {
      if (mounted) closeUnits();
      widget.close();
      widget.after?.call();
    }

    if (columns.every((column) => column.type == ColumnType.quantity)) {
      // The container outlives the panels, which the pick closes.
      final pick = chooseQuantityUnit(context, columns, unit);
      closeBothPanels();
      await pick;
      return;
    }
    await widget.before?.call();
    if (!mounted) return;
    final changed = await changeColumnsTypeAfterConfirmingLostValues(
      context,
      columns,
      ColumnType.quantity,
      quantityUnit: unit,
    );
    // The units stay open: another one can be picked.
    if (!changed) return;
    closeBothPanels();
  }

  Widget _hint(ColumnType type) => Text(
    type.hint,
    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
  );

  /// What the columns are set to in the panel a type opens beside the list,
  /// in the accent color once they share a setting, then the arrow of that
  /// panel. The example of the type while the columns do not have it.
  Widget _besidePanelTrailing({
    required ColumnType type,
    required String settingLabel,
    required bool settingIsSharedAndChosen,
    required bool isOpen,
  }) {
    final hasType = _sharedType == type;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!hasType)
          _hint(type)
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              settingLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: settingIsSharedAndChosen
                    ? AppColors.accent
                    : AppColors.textMuted,
              ),
            ),
          ),
        const SizedBox(width: 8),
        AppIcon(
          AppIcons.chevronRight,
          size: 10,
          color: isOpen || hasType ? AppColors.accent : AppColors.textMuted,
        ),
      ],
    );
  }

  /// Opens the units beside the list, rather than below the types: the
  /// picker is too tall to unfold there. The type changes only once a unit is
  /// picked.
  Widget _quantityItem() {
    final units = {for (final column in widget.columns) column.quantityUnit};
    return Popover(
      width: quantityUnitPanelWidth,
      opensBesideEnclosingPanel: true,
      anchorBuilder: (context, toggle, isOpen) => PanelItem(
        key: const Key('quantity-type-item'),
        icon: ColumnType.quantity.icon,
        label: ColumnType.quantity.label,
        selected: _sharedType == ColumnType.quantity,
        trailing: _besidePanelTrailing(
          type: ColumnType.quantity,
          settingLabel: units.length > 1
              ? 'Plusieurs unités'
              : units.single?.symbol ?? 'Choisir l\'unité',
          settingIsSharedAndChosen: units.length == 1 && units.single != null,
          isOpen: isOpen,
        ),
        onTap: toggle,
      ),
      // Picking the unit ends the choice of the type: both panels close.
      panelBuilder: (context, close) => QuantityUnitPanel(
        columns: widget.columns,
        close: close,
        onPick: (columns, unit) => _chooseQuantityUnit(columns, unit, close),
      ),
    );
  }

  /// Opens the linked sheet and the relation beside the list, as the units of
  /// a quantity. The type changes only once a sheet is picked; both panels
  /// then stay open, for the relation.
  Widget _referenceItem() {
    final targetSheetIds = {
      for (final column in widget.columns) column.reference?.targetSheetId,
    };
    final sheetNames = {
      for (final sheet in ref.watch(sheetsProvider).value ?? const <Sheet>[])
        sheet.id: sheet.name,
    };
    return Popover(
      width: referenceConfigPanelWidth,
      opensBesideEnclosingPanel: true,
      anchorBuilder: (context, toggle, isOpen) => PanelItem(
        key: const Key('reference-type-item'),
        icon: ColumnType.reference.icon,
        label: ColumnType.reference.label,
        selected: _sharedType == ColumnType.reference,
        trailing: _besidePanelTrailing(
          type: ColumnType.reference,
          settingLabel: targetSheetIds.length > 1
              ? 'Plusieurs feuilles'
              : sheetNames[targetSheetIds.single] ?? 'Choisir la feuille',
          settingIsSharedAndChosen:
              targetSheetIds.length == 1 &&
              sheetNames.containsKey(targetSheetIds.single),
          isOpen: isOpen,
        ),
        onTap: toggle,
      ),
      panelBuilder: (context, _) => ReferenceConfigPanel(
        columns: widget.columns,
        beforeTypeChange: widget.before,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final type in ColumnType.values)
        switch (type) {
          ColumnType.quantity => _quantityItem(),
          ColumnType.reference => _referenceItem(),
          _ => PanelItem(
            icon: type.icon,
            label: type.label,
            selected: type == _sharedType,
            trailing: type == _sharedType ? null : _hint(type),
            onTap: () => _choose(type),
          ),
        },
    ],
  );
}

/// Opens the types beside the menu, which stays open, as the constraints do.
class _ColumnTypeItem extends StatelessWidget {
  const _ColumnTypeItem({
    required this.columns,
    required this.icon,
    required this.labelPrefix,
    required this.label,
    required this.closeMenu,
  });

  final List<ColumnDef> columns;
  final AppIconData icon;
  final String labelPrefix;
  final String label;

  /// Picking a type ends with the menu: the types close along with it.
  final VoidCallback closeMenu;

  @override
  Widget build(BuildContext context) => Popover(
    width: columnTypePanelWidth,
    opensBesideEnclosingPanel: true,
    anchorBuilder: (context, toggle, isOpen) => _Action(
      key: const Key('column-type'),
      icon: icon,
      labelPrefix: labelPrefix,
      label: label,
      on: isOpen,
      trailing: AppIcon(
        AppIcons.chevronRight,
        size: 10,
        color: isOpen ? AppColors.accent : AppColors.textMuted,
      ),
      onTap: toggle,
    ),
    panelBuilder: (context, _) =>
        ColumnTypePanel(columns: columns, close: closeMenu),
  );
}

/// Opens the constraints beside the menu, which stays open.
class _ConstraintsItem extends ConsumerWidget {
  const _ConstraintsItem({required this.column});

  /// As the menu was opened with: the summary follows the column as it is
  /// stored.
  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref
            .watch(columnsProvider(column.sheetId))
            .value
            ?.where((other) => other.id == column.id)
            .firstOrNull ??
        column;
    return _constraintsPopover(current);
  }

  static Widget _constraintsPopover(ColumnDef column) => Popover(
    width: columnConstraintsPanelWidth,
    opensBesideEnclosingPanel: true,
    anchorBuilder: (context, toggle, isOpen) => _Action(
      key: const Key('column-constraints'),
      icon: AppIcons.constraints,
      label: 'Contraintes',
      on: isOpen,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            constraintsSummary(column),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: column.constraints.isEmpty
                  ? AppColors.textMuted
                  : AppColors.accent,
            ),
          ),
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
    panelBuilder: (context, close) => ColumnConstraintsPanel(column: column),
  );
}

class _SortButton extends StatelessWidget {
  const _SortButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final AppIconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.text;
    return Semantics(
      button: true,
      selected: selected,
      child: _Bordered(
        selected: selected,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: color,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const double referenceConfigPanelWidth = 280;

/// The linked sheet and the relation of [columns]. Those that are not all
/// Reference columns yet become ones only once a sheet is picked, with the
/// relation chosen before; until then, the relation is only remembered here.
class ReferenceConfigPanel extends ConsumerStatefulWidget {
  const ReferenceConfigPanel({
    super.key,
    required this.columns,
    this.beforeTypeChange,
  });

  /// The settings apply to all of them; what they share shows as picked.
  /// [columns] all belong to the same sheet.
  final List<ColumnDef> columns;

  /// Called right before the columns become Reference columns.
  final Future<void> Function()? beforeTypeChange;

  @override
  ConsumerState<ReferenceConfigPanel> createState() =>
      _ReferenceConfigPanelState();
}

class _ReferenceConfigPanelState extends ConsumerState<ReferenceConfigPanel> {
  /// The relation the columns get once they become Reference columns.
  Cardinality? _cardinalityChosenBeforeTheType;

  /// The columns as they are now: [widget.columns] may be those the panel was
  /// opened with, before they became Reference columns.
  List<ColumnDef> _currentColumns() {
    final stored = {
      for (final column
          in ref.watch(columnsProvider(widget.columns.first.sheetId)).value ??
              const <ColumnDef>[])
        column.id: column,
    };
    return [for (final column in widget.columns) stored[column.id] ?? column];
  }

  Future<void> _pickSheet(
    List<ColumnDef> columns,
    SheetId targetSheetId,
    Cardinality cardinality,
  ) async {
    if (columns.every((column) => column.type == ColumnType.reference)) {
      await ref
          .read(workbookServiceProvider)
          .configureColumnsReference(
            columns,
            (current) => ReferenceConfig(
              targetSheetId: targetSheetId,
              cardinality: current.cardinality,
            ),
          );
      return;
    }
    await widget.beforeTypeChange?.call();
    if (!mounted) return;
    await changeColumnsTypeAfterConfirmingLostValues(
      context,
      columns,
      ColumnType.reference,
      reference: ReferenceConfig(
        targetSheetId: targetSheetId,
        cardinality: cardinality,
      ),
    );
  }

  void _pickCardinality(List<ColumnDef> columns, Cardinality cardinality) {
    if (columns.every((column) => column.type == ColumnType.reference)) {
      ref
          .read(workbookServiceProvider)
          .configureColumnsReference(
            columns,
            (current) => current.copyWith(cardinality: cardinality),
          );
      return;
    }
    setState(() => _cardinalityChosenBeforeTheType = cardinality);
  }

  @override
  Widget build(BuildContext context) {
    final columns = _currentColumns();
    final configs = [
      for (final column in columns) column.reference ?? const ReferenceConfig(),
    ];
    final targetSheetIds = {for (final config in configs) config.targetSheetId};
    final sharedTargetSheetId = targetSheetIds.length == 1
        ? targetSheetIds.single
        : null;
    final allReference = columns.every(
      (column) => column.type == ColumnType.reference,
    );
    final cardinality = allReference
        ? configs.first.cardinality
        : _cardinalityChosenBeforeTheType ?? configs.first.cardinality;
    final sheets = ref.watch(sheetsProvider).value ?? const [];
    final others = [
      for (final sheet in sheets)
        if (sheet.id != columns.first.sheetId) sheet,
    ];

    const label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColors.textSubtle,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PanelTitle(
          columns.length > 1 ? 'Liaison des colonnes' : 'Liaison de la colonne',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Feuille liée', style: label),
              const SizedBox(height: 6),
              if (others.isEmpty)
                const Text(
                  'Aucune autre feuille. Ajoutez un onglet pour créer une '
                  'relation.',
                  style: AppText.help,
                ),
              for (final (index, sheet) in others.indexed) ...[
                if (index > 0) const SizedBox(height: 6),
                _SheetChoice(
                  name: sheet.name,
                  selected: sheet.id == sharedTargetSheetId,
                  onTap: () => _pickSheet(columns, sheet.id, cardinality),
                ),
              ],
              const SizedBox(height: 12),
              const Text('Relation', style: label),
              const SizedBox(height: 6),
              Segmented<Cardinality>(
                expanded: true,
                selected: cardinality,
                onSelected: (value) => _pickCardinality(columns, value),
                options: const [
                  (value: Cardinality.one, label: '1 – n', icon: null),
                  (value: Cardinality.many, label: 'n – n', icon: null),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                cardinality == Cardinality.many
                    ? 'Chaque cellule peut pointer vers plusieurs lignes de la '
                          'feuille liée.'
                    : 'Chaque cellule pointe vers une seule ligne de la '
                          'feuille liée.',
                style: AppText.help,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Runs from edge to edge of the panel.
class _Action extends StatelessWidget {
  const _Action({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.labelPrefix,
    this.trailing,
    this.on = false,
    this.danger = false,
  });

  final AppIconData icon;
  final String label;
  final VoidCallback? onTap;
  final String? labelPrefix;
  final Widget? trailing;

  /// An active action ("Ne plus regrouper") is in the accent color, without
  /// background.
  final bool on;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = !enabled
        ? AppColors.textMuted
        : danger
        ? AppColors.danger
        : (on ? AppColors.accent : AppColors.text);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: on,
      child: AppInkWell(
        onTap: onTap,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              AppIcon(icon, color: on || danger ? color : AppColors.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (labelPrefix != null)
                        TextSpan(
                          text: labelPrefix,
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                      TextSpan(text: label),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: color,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _Bordered extends StatelessWidget {
  const _Bordered({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accentTint : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.fieldBorder,
        ),
      ),
      child: AppInkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: child,
      ),
    );
  }
}

class _SheetChoice extends StatelessWidget {
  const _SheetChoice({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.text;
    return Semantics(
      button: true,
      selected: selected,
      child: _Bordered(
        selected: selected,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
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
    );
  }
}
