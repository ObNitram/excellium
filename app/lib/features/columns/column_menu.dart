import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/popover.dart';
import '../../shared/segmented.dart';
import '../../shared/providers.dart';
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
    this.typeSectionInitiallyUnfolded = false,
  });

  final ColumnDef column;
  final VoidCallback close;
  final VoidCallback onRename;

  final bool typeSectionInitiallyUnfolded;

  @override
  ConsumerState<ColumnMenu> createState() => _ColumnMenuState();
}

class _ColumnMenuState extends ConsumerState<ColumnMenu> {
  late bool _typeSectionUnfolded = widget.typeSectionInitiallyUnfolded;
  int _filterReset = 0;

  @override
  Widget build(BuildContext context) {
    final column = widget.column;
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
        if (column.type == ColumnType.singleCategory)
          _Action(
            icon: AppIcons.kanban,
            label: 'Utiliser comme vue Kanban',
            onTap: () {
              view.setLayout(ViewLayout.kanban(column.id));
              widget.close();
            },
          ),
        if (column.type == ColumnType.date)
          _Action(
            icon: AppIcons.calendar,
            label: 'Utiliser comme vue Calendrier',
            onTap: () {
              view.setLayout(ViewLayout.calendar(column.id));
              widget.close();
            },
          ),
        const PanelDivider(),
        _Action(
          icon: column.type.icon,
          labelPrefix: 'Type : ',
          label: columnTypeLabel(column),
          trailing: AppIcon(
            AppIcons.chevronDown,
            size: 10,
            color: AppColors.text,
            turns: _typeSectionUnfolded ? 2 : 0,
          ),
          onTap: () =>
              setState(() => _typeSectionUnfolded = !_typeSectionUnfolded),
        ),
        if (_typeSectionUnfolded)
          ColumnTypeList(column: column, close: widget.close),
        const PanelDivider(),
        _Action(
          icon: AppIcons.delete,
          label: 'Supprimer la colonne',
          danger: true,
          // A sheet always has at least one column.
          onTap: columnCount > 1
              ? () {
                  widget.close();
                  deleteColumn(context, column);
                }
              : null,
        ),
      ],
    );
  }
}

/// Shared by the header and the edit bar. Picking a type applies it.
class ColumnTypeList extends ConsumerStatefulWidget {
  const ColumnTypeList({
    super.key,
    required this.column,
    required this.close,
    this.before,
    this.after,
  });

  final ColumnDef column;
  final VoidCallback close;

  /// Called right before the type changes.
  final Future<void> Function()? before;

  /// Called once the type has changed and the panel is closed.
  final VoidCallback? after;

  @override
  ConsumerState<ColumnTypeList> createState() => _ColumnTypeListState();
}

class _ColumnTypeListState extends ConsumerState<ColumnTypeList> {
  /// Beside the list, so that the type and the unit are both in view.
  final _quantityUnitPanel = PopoverController();

  Future<void> _choose(ColumnType type) async {
    final selection = ref.read(selectionProvider.notifier);
    if (type != widget.column.type) {
      await widget.before?.call();
      if (!mounted) return;
      final changed = await changeColumnTypeAfterConfirmingLostValues(
        context,
        widget.column,
        type,
      );
      // The list stays open: another type can be picked.
      if (!changed) return;
    }
    // A formula is entered in the edit bar: the column gets selected so that it
    // can be written right away.
    if (type == ColumnType.formula) selection.selectColumn(widget.column.id);
    // A reference or a unit is configured right after: the panel stays open.
    if (type == ColumnType.reference) return;
    if (type == ColumnType.quantity) {
      if (mounted) _quantityUnitPanel.toggle();
      return;
    }
    widget.close();
    widget.after?.call();
  }

  Widget _hint(ColumnType type) => Text(
    type.hint,
    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
  );

  /// Opens the units beside the list, rather than below the types: the
  /// picker is too tall to unfold there.
  Widget _quantityItem() {
    final isQuantity = widget.column.type == ColumnType.quantity;
    final unit = widget.column.quantityUnit;
    return Popover(
      controller: _quantityUnitPanel,
      width: quantityUnitPanelWidth,
      opensBesideEnclosingPanel: true,
      anchorBuilder: (context, toggle, isOpen) => PanelItem(
        key: const Key('quantity-type-item'),
        icon: ColumnType.quantity.icon,
        label: ColumnType.quantity.label,
        selected: isQuantity,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isQuantity)
              _hint(ColumnType.quantity)
            else
              Text(
                unit?.symbol ?? 'Choisir l\'unité',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: unit == null ? AppColors.textMuted : AppColors.accent,
                ),
              ),
            const SizedBox(width: 8),
            AppIcon(
              AppIcons.chevronRight,
              size: 10,
              color: isOpen || isQuantity
                  ? AppColors.accent
                  : AppColors.textMuted,
            ),
          ],
        ),
        onTap: isQuantity ? toggle : () => _choose(ColumnType.quantity),
      ),
      // Picking the unit ends the choice of the type: both panels close.
      panelBuilder: (context, close) => QuantityUnitPanel(
        column: widget.column,
        close: () {
          close();
          widget.close();
          widget.after?.call();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final type in ColumnType.values)
        if (type == ColumnType.quantity)
          _quantityItem()
        else
          PanelItem(
            icon: type.icon,
            label: type.label,
            selected: type == widget.column.type,
            trailing: type == widget.column.type ? null : _hint(type),
            onTap: () => _choose(type),
          ),
      if (widget.column.type == ColumnType.reference)
        ReferenceConfigEditor(column: widget.column),
    ],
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

class ReferenceConfigEditor extends ConsumerWidget {
  const ReferenceConfigEditor({super.key, required this.column});

  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = column.reference ?? const ReferenceConfig();
    final sheets = ref.watch(sheetsProvider).value ?? const [];
    final others = [
      for (final sheet in sheets)
        if (sheet.id != column.sheetId) sheet,
    ];
    final service = ref.read(workbookServiceProvider);
    final many = config.cardinality == Cardinality.many;

    const label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColors.textSubtle,
    );
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.gridLine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
              selected: sheet.id == config.targetSheetId,
              onTap: () => service.configureReference(
                column,
                ReferenceConfig(
                  targetSheetId: sheet.id,
                  cardinality: config.cardinality,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Text('Relation', style: label),
          const SizedBox(height: 6),
          Segmented<Cardinality>(
            expanded: true,
            selected: config.cardinality,
            onSelected: (value) => service.configureReference(
              column,
              config.copyWith(cardinality: value),
            ),
            options: const [
              (value: Cardinality.one, label: '1 – n', icon: null),
              (value: Cardinality.many, label: 'n – n', icon: null),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            many
                ? 'Chaque cellule peut pointer vers plusieurs lignes de la '
                      'feuille liée.'
                : 'Chaque cellule pointe vers une seule ligne de la feuille '
                      'liée.',
            style: AppText.help,
          ),
        ],
      ),
    );
  }
}

/// Runs from edge to edge of the panel.
class _Action extends StatelessWidget {
  const _Action({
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
