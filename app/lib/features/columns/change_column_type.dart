import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../grid/column_type_ui.dart';
import '../views/view_providers.dart';
import 'quantity_unit_editor.dart';

/// Asks for confirmation when values of [columns] would not survive the
/// change, then changes them all in one step. Returns false when the types are
/// left as they were. [columns] all belong to the same sheet.
///
/// With [quantityUnit], they all end up Quantity columns in that unit, those
/// that already were included (see [WorkbookService.changeColumnsType]). With
/// [reference], they all end up Reference columns linked as it says.
Future<bool> changeColumnsTypeAfterConfirmingLostValues(
  BuildContext context,
  List<ColumnDef> columns,
  ColumnType type, {
  QuantityUnit? quantityUnit,
  ReferenceConfig? reference,
}) async {
  final changing = [
    for (final column in columns)
      if (column.type != type) column,
  ];
  if (changing.isEmpty && quantityUnit == null && reference == null) {
    return true;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  final service = container.read(workbookServiceProvider);
  // Read from the store rather than from the rows on screen: the sheet of a
  // column changed from the schema may never have been displayed, and an entry
  // saved just before the change must be counted.
  final rows = await container
      .read(storeProvider)
      .rows
      .getRows(columns.first.sheetId);
  // Over all the columns, those that already have the type included: "3 values
  // out of 6" counts the values that stay too.
  final lostValues = columns
      .map(
        (column) => _LostValues.byChangingType(
          rows,
          column,
          type,
          quantityUnit: quantityUnit,
        ),
      )
      .reduce((total, ofColumn) => total + ofColumn);

  if (lostValues.isNotEmpty) {
    if (!context.mounted) return false;
    final several = columns.length > 1;
    final target = quantityUnit == null
        ? type.label
        : quantityTypeLabel(quantityUnit);
    final confirmed = await confirmDelete(
      context,
      title: several
          ? 'Changer le type des ${columns.length} colonnes en $target ?'
          : 'Changer le type de « ${columns.single.label} » en $target ?',
      message:
          '${lostValues.describe(type, target, severalColumns: several)} '
          'Ctrl+Z annule le changement.',
      action: 'Changer le type',
    );
    if (!confirmed) return false;
  }
  await service.changeColumnsType(
    columns,
    type,
    quantityUnit: quantityUnit,
    reference: reference,
  );
  final sheetId = columns.first.sheetId;
  final view = container.read(viewSpecProvider(sheetId).notifier);
  for (final column in changing) {
    view.keepFilterFitting(column.id, type);
  }
  if (quantityUnit != null) {
    convertQuantityFiltersOfView(container, sheetId, {
      for (final column in columns)
        if (column.type == type) column.id: column.quantityUnit,
    }, quantityUnit);
  }
  return true;
}

class _LostValues {
  const _LostValues({
    required this.filled,
    required this.erased,
    required this.reducedToFirstCategory,
  });

  /// Counts with [convertCellValue], which is what the change itself applies,
  /// with the same units.
  factory _LostValues.byChangingType(
    List<SheetRow> rows,
    ColumnDef column,
    ColumnType type, {
    QuantityUnit? quantityUnit,
  }) {
    final sourceUnit = column.type == ColumnType.quantity
        ? column.quantityUnit
        : null;
    final targetUnit = type == ColumnType.quantity
        ? quantityUnit ??
              unitOnBecomingQuantity(column, [
                for (final row in rows) row[column.id],
              ])
        : null;
    var filled = 0;
    var erased = 0;
    var reducedToFirstCategory = 0;
    for (final row in rows) {
      final before = row[column.id];
      if (before == null) continue;
      filled++;
      final after = convertCellValue(
        before,
        type,
        sourceUnit: sourceUnit,
        targetUnit: targetUnit,
        sourceCategories: column.categories,
      );
      if (after == null) {
        erased++;
      } else if (after is CategoryValue &&
          column.categoriesOf(before).length >
              column.categoryNamesOf(after).length) {
        reducedToFirstCategory++;
      }
    }
    return _LostValues(
      filled: filled,
      erased: erased,
      reducedToFirstCategory: reducedToFirstCategory,
    );
  }

  final int filled;
  final int erased;
  final int reducedToFirstCategory;

  _LostValues operator +(_LostValues other) => _LostValues(
    filled: filled + other.filled,
    erased: erased + other.erased,
    reducedToFirstCategory:
        reducedToFirstCategory + other.reducedToFirstCategory,
  );

  bool get isNotEmpty => erased > 0 || reducedToFirstCategory > 0;

  /// [target] names [type], with its unit if it has one: "Quantité (km)".
  String describe(
    ColumnType type,
    String target, {
    required bool severalColumns,
  }) => [
    if (erased > 0)
      type == ColumnType.formula
          ? _erasedByFormula
          : _erasedBy(target, severalColumns: severalColumns),
    if (reducedToFirstCategory == 1)
      'Une cellule contient plusieurs catégories : seule la première sera '
          'gardée.'
    else if (reducedToFirstCategory > 1)
      '$reducedToFirstCategory cellules contiennent plusieurs catégories : '
          'seule la première sera gardée.',
  ].join(' ');

  /// Every value is erased: a formula column computes its values.
  String get _erasedByFormula => erased == 1
      ? 'Une colonne Formule calcule ses valeurs : la valeur saisie sera '
            'effacée.'
      : 'Une colonne Formule calcule ses valeurs : les $erased valeurs '
            'saisies seront effacées.';

  String _erasedBy(String target, {required bool severalColumns}) {
    final ofTheColumns = severalColumns ? 'des colonnes' : 'de la colonne';
    if (erased == filled) {
      return erased == 1
          ? 'La valeur $ofTheColumns ne peut pas être convertie en $target : '
                'elle sera effacée.'
          : 'Aucune des $filled valeurs $ofTheColumns ne peut être convertie '
                'en $target : elles seront effacées.';
    }
    return erased == 1
        ? 'Une valeur sur $filled ne peut pas être convertie en $target : '
              'elle sera effacée.'
        : '$erased valeurs sur $filled ne peuvent pas être converties en '
              '$target : elles seront effacées.';
  }
}
