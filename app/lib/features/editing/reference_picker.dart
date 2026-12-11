import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../columns/column_menu.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import '../styling/pill_color_item.dart';
import '../workbook/workbook_providers.dart';

/// The magnifier sets the columns of the linked sheet in which to search; the
/// search button opens the field and the list of the rows found.
class ReferencePicker extends ConsumerWidget {
  const ReferencePicker({super.key, required this.row, required this.column});

  final SheetRow row;
  final ColumnDef column;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = column.reference ?? const ReferenceConfig();
    final target = config.targetSheetId;
    final sheets = ref.watch(sheetsProvider).value ?? const [];
    Sheet? targetSheet;
    for (final sheet in sheets) {
      if (sheet.id == target) targetSheet = sheet;
    }

    final relation = Popover(
      width: referenceConfigPanelWidth,
      anchorBuilder: (context, toggle, _) => TextButton(
        onPressed: toggle,
        child: const Text('Paramétrer la relation'),
      ),
      panelBuilder: (context, close) => ReferenceConfigPanel(columns: [column]),
    );

    if (target == null || targetSheet == null) {
      return Row(
        children: [
          const Flexible(
            child: Text(
              'Aucune feuille liée pour cette colonne.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(width: 8),
          relation,
        ],
      );
    }

    final labels = ref.watch(rowLabelsProvider(target));
    final value = row[column.id];
    final many = config.cardinality == Cardinality.many;
    final inSheetOrder = value is ReferenceValue
        ? rowIdsInSheetOrder(
            value.rowIds,
            ref.watch(rowPositionsProvider(target)),
          )
        : const <RowId>[];
    final current = many ? inSheetOrder : inSheetOrder.take(1).toList();

    // As in the mockup: a single field, with the magnifier that sets the search
    // columns on the left. Clicking in the field opens the list of rows, where
    // the search is typed.
    return Row(
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, minWidth: 240),
            child: Container(
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.fieldBorder),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  Popover(
                    width: 300,
                    anchorBuilder: (context, toggle, _) => Tooltip(
                      message: 'Paramétrer la recherche',
                      // Without this Material, the hover would be painted under
                      // the background of the field.
                      child: Material(
                        type: MaterialType.transparency,
                        child: AppInkWell(
                          onTap: toggle,
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(5),
                          ),
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.only(left: 8, right: 6),
                            decoration: const BoxDecoration(
                              border: Border(
                                right: BorderSide(color: AppColors.headerLine),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(AppIcons.search),
                                SizedBox(width: 4),
                                AppIcon(AppIcons.chevronDown, size: 10),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    panelBuilder: (context, close) =>
                        _SearchColumns(column: column, target: targetSheet!),
                  ),
                  Expanded(
                    child: Popover(
                      width: 420,
                      anchorBuilder: (context, toggle, _) => Semantics(
                        button: true,
                        child: AppInkWell(
                          onTap: toggle,
                          hoverColor: Colors.transparent,
                          mouseCursor: SystemMouseCursors.text,
                          child: Container(
                            height: 30,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              'Rechercher dans ${targetSheet!.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                      panelBuilder: (context, close) => _ReferenceSearch(
                        row: row,
                        column: column,
                        close: close,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: current.isEmpty
                ? const Text(
                    'Aucune référence',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppColors.textSubtle,
                    ),
                  )
                : Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final id in current)
                        _ReferencePill(
                          column: column,
                          rowId: id,
                          label: labels[id] ?? 'Ligne supprimée',
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(width: 10),
        relation,
      ],
    );
  }
}

/// A row the cell references. A right click opens its menu, which gives it a
/// color.
class _ReferencePill extends StatefulWidget {
  const _ReferencePill({
    required this.column,
    required this.rowId,
    required this.label,
  });

  final ColumnDef column;
  final RowId rowId;
  final String label;

  @override
  State<_ReferencePill> createState() => _ReferencePillState();
}

class _ReferencePillState extends State<_ReferencePill> {
  final _menu = PopoverController();

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      // The menu opens below the pill. Its button is nothing: the pill lies
      // above it, so that a click on the pill closes the menu like a click
      // anywhere else.
      Positioned.fill(
        child: Popover(
          controller: _menu,
          width: 240,
          anchorBuilder: (context, toggle, isOpen) => const SizedBox.expand(),
          panelBuilder: (context, close) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              PillColorItem(
                column: widget.column,
                pillKey: widget.rowId.value,
                closeMenu: close,
              ),
            ],
          ),
        ),
      ),
      GestureDetector(
        onSecondaryTap: _menu.toggle,
        // As wide as its label, rather than as the room the bar leaves.
        child: IntrinsicWidth(
          child: CategoryPill(
            widget.label,
            height: 24,
            color: widget.column.pillColors[widget.rowId.value],
          ),
        ),
      ),
    ],
  );
}

class _SearchColumns extends ConsumerWidget {
  const _SearchColumns({required this.column, required this.target});

  final ColumnDef column;
  final Sheet target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = column.reference ?? const ReferenceConfig();
    final targetColumns =
        ref.watch(columnsProvider(target.id)).value ?? const [];
    // When nothing is set, the search uses the first column.
    final searched = config.searchColumnIds.isEmpty && targetColumns.isNotEmpty
        ? [targetColumns.first.id]
        : config.searchColumnIds;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Rechercher dans'),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          child: Text(
            'Colonnes de « ${target.name} » prises en compte par la recherche.',
            style: AppText.help,
          ),
        ),
        for (final candidate in targetColumns)
          CheckRow(
            checked: searched.contains(candidate.id),
            icon: candidate.type.icon,
            label: columnTitle(candidate),
            detail: candidate.type.label,
            onChanged: (_) => _toggle(ref, config, searched, candidate.id),
          ),
      ],
    );
  }

  void _toggle(
    WidgetRef ref,
    ReferenceConfig config,
    List<ColumnId> searched,
    ColumnId id,
  ) {
    final next = searched.contains(id)
        ? [
            for (final other in searched)
              if (other != id) other,
          ]
        : [...searched, id];
    // There is always at least one search column.
    if (next.isEmpty) return;
    ref
        .read(workbookServiceProvider)
        .configureReference(column, config.copyWith(searchColumnIds: next));
  }
}

/// The search of the rows of the linked sheet, and the rows found. A column of
/// single references closes the panel once a row is picked.
class _ReferenceSearch extends ConsumerStatefulWidget {
  const _ReferenceSearch({
    required this.row,
    required this.column,
    required this.close,
  });

  final SheetRow row;
  final ColumnDef column;
  final VoidCallback close;

  @override
  ConsumerState<_ReferenceSearch> createState() => _ReferenceSearchState();
}

class _ReferenceSearchState extends ConsumerState<_ReferenceSearch> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final column = widget.column;
    final config = column.reference ?? const ReferenceConfig();
    final target = config.targetSheetId!;
    final targetColumns = ref.watch(columnsProvider(target)).value ?? const [];
    final targetRows = ref.watch(rowsProvider(target)).value ?? const [];
    // The row is read again on every build, to reflect the choices made while
    // the panel is open.
    final rows = ref.watch(rowsProvider(column.sheetId)).value ?? const [];
    var row = widget.row;
    for (final candidate in rows) {
      if (candidate.id == row.id) row = candidate;
    }
    final value = row[column.id];
    final targetRowPositions = ref.watch(rowPositionsProvider(target));
    final held = value is ReferenceValue
        ? rowIdsInSheetOrder(value.rowIds, targetRowPositions)
        : const <RowId>[];
    final many = config.cardinality == Cardinality.many;
    // A 1–n cell shows a single row, and only that one is selected.
    final current = many ? held : held.take(1).toList();

    final found = searchRows(
      targetRows,
      targetColumns,
      searchColumnIds: config.searchColumnIds,
      query: _query,
    );

    // A click on a row leaves the focus in the field, where the next search is
    // typed.
    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SizedBox(
              height: 32,
              child: TextField(
                autofocus: true,
                onChanged: (text) => setState(() => _query = text),
                style: const TextStyle(fontSize: 13),
                textAlignVertical: TextAlignVertical.center,
                decoration: const InputDecoration(
                  // Without loose constraints, the decorator stretches the icon
                  // to its minimum width.
                  prefixIcon: Padding(
                    padding: EdgeInsets.only(left: 10, right: 2),
                    child: AppIcon(AppIcons.search, size: 14),
                  ),
                  prefixIconConstraints: BoxConstraints(),
                  hintText: 'Rechercher une ligne',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
              ),
            ),
          ),
          if (found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Text(
                _query.trim().isEmpty
                    ? 'Aucune ligne à référencer dans la feuille liée pour '
                          'l\'instant.'
                    : 'Aucun résultat pour « ${_query.trim()} ».',
                style: AppText.help,
              ),
            ),
          for (final candidate in found)
            PanelItem(
              label: rowLabel(candidate, targetColumns),
              selected: current.contains(candidate.id),
              onTap: () async {
                await ref.read(pendingSavesProvider.notifier).save(row, {
                  column: toggleReference(
                    value,
                    candidate.id,
                    cardinality: config.cardinality,
                    referencedRowPositions: targetRowPositions,
                  ),
                });
                if (!many) widget.close();
              },
            ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSubtle,
                  textStyle: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onPressed: widget.close,
                child: const Text('Fermer'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
