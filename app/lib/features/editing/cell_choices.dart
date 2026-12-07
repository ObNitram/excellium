import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/app_icons.dart';
import '../../shared/popover.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import 'reference_picker.dart';

/// Whether the arrow of the cells of [type] opens a [CellChoices] panel.
bool hasCellChoices(ColumnType type) =>
    type.isCategory || type == ColumnType.reference;

/// Opens below a cell, from its arrow: the categories of the column, or the
/// search of the rows of the linked sheet.
class CellChoices extends StatelessWidget {
  const CellChoices({
    super.key,
    required this.row,
    required this.column,
    required this.close,
  });

  final SheetRow row;
  final ColumnDef column;
  final VoidCallback close;

  /// The panel is at least this wide, and as wide as its cell beyond.
  static double minimumWidth(ColumnType type) =>
      type == ColumnType.reference ? 320 : 260;

  @override
  Widget build(BuildContext context) {
    if (column.type.isCategory) {
      return _CategoryChoices(row: row, column: column, close: close);
    }
    if (column.reference?.targetSheetId == null) {
      return const PanelNote(
        'Aucune feuille liée pour cette colonne : paramétrez la relation '
        'depuis la barre d\'édition.',
      );
    }
    return ReferenceSearch(row: row, column: column, close: close);
  }
}

/// A click on a category gives it to the cell, or takes it away from it; in a
/// single-category column, it also closes the panel. The field filters the
/// categories, case and accents ignored, and adds the one typed when the
/// column does not have it.
class _CategoryChoices extends ConsumerStatefulWidget {
  const _CategoryChoices({
    required this.row,
    required this.column,
    required this.close,
  });

  final SheetRow row;
  final ColumnDef column;
  final VoidCallback close;

  @override
  ConsumerState<_CategoryChoices> createState() => _CategoryChoicesState();
}

class _CategoryChoicesState extends ConsumerState<_CategoryChoices> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sheetId = widget.column.sheetId;
    // Read again on every build: the choices made while the panel is open,
    // and the categories added from it.
    final column =
        (ref.watch(columnsProvider(sheetId)).value ?? const <ColumnDef>[])
            .where((column) => column.id == widget.column.id)
            .firstOrNull ??
        widget.column;
    final row =
        (ref.watch(rowsProvider(sheetId)).value ?? const <SheetRow>[])
            .where((row) => row.id == widget.row.id)
            .firstOrNull ??
        widget.row;
    final value = row[column.id];
    final current = value is CategoryValue
        ? value.categories
        : const <String>[];
    final multiple = column.type == ColumnType.multiCategory;

    final typed = _query.text.trim();
    final searched = normalizeFormulaName(typed);
    final found = [
      for (final category in column.options)
        if (normalizeFormulaName(category).contains(searched)) category,
    ];
    final canAdd =
        typed.isNotEmpty &&
        !column.options.any(
          (category) => normalizeFormulaName(category) == searched,
        );

    void choose(String category) {
      ref
          .read(pendingSavesProvider.notifier)
          .toggleCellCategory(row, column, category);
      if (multiple) {
        _query.clear();
        setState(() {});
      } else {
        widget.close();
      }
    }

    // A click on a category leaves the focus in the field, where the next
    // one is typed.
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
                controller: _query,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (found.isNotEmpty) {
                    choose(found.first);
                  } else if (canAdd) {
                    choose(typed);
                  }
                },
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
                  hintText: 'Rechercher ou ajouter',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
              ),
            ),
          ),
          if (column.options.isEmpty && !canAdd)
            const PanelNote(
              'Aucune catégorie dans cette colonne pour l\'instant : tapez un '
              'nom pour l\'ajouter.',
            ),
          for (final category in found)
            PanelItem(
              label: category,
              selected: current.contains(category),
              onTap: () => choose(category),
            ),
          if (canAdd)
            PanelItem(
              icon: AppIcons.plus,
              iconSize: 14,
              label: 'Ajouter « $typed »',
              onTap: () => choose(typed),
            ),
        ],
      ),
    );
  }
}
