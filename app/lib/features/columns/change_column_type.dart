import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../grid/column_type_ui.dart';

/// Asks for confirmation when values of [column] would not survive the change.
/// Returns false when the type is left as it was.
Future<bool> changeColumnTypeAfterConfirmingLostValues(
  BuildContext context,
  ColumnDef column,
  ColumnType type,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final service = container.read(workbookServiceProvider);
  // Read from the store rather than from the rows on screen: the sheet of a
  // column changed from the schema may never have been displayed, and an entry
  // saved just before the change must be counted.
  final rows = await container
      .read(storeProvider)
      .rows
      .getRows(column.sheetId);
  final lostValues = _LostValues.byChangingType(rows, column, type);

  if (lostValues.isNotEmpty) {
    if (!context.mounted) return false;
    final confirmed = await confirmDelete(
      context,
      title: 'Changer le type de « ${column.label} » en ${type.label} ?',
      message: '${lostValues.describe(type)} Ctrl+Z annule le changement.',
      action: 'Changer le type',
    );
    if (!confirmed) return false;
  }
  await service.changeColumnType(column, type);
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
    ColumnType type,
  ) {
    final sourceUnit = column.type == ColumnType.quantity
        ? column.quantityUnit
        : null;
    final targetUnit = type == ColumnType.quantity
        ? unitOnBecomingQuantity(column, [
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
      );
      if (after == null) {
        erased++;
      } else if (before is CategoryValue &&
          after is CategoryValue &&
          after.categories.length < before.categories.length) {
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

  bool get isNotEmpty => erased > 0 || reducedToFirstCategory > 0;

  String describe(ColumnType type) => [
    if (erased > 0)
      type == ColumnType.formula ? _erasedByFormula : _erasedBy(type),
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

  String _erasedBy(ColumnType type) {
    final target = type.label;
    if (erased == filled) {
      return erased == 1
          ? 'La valeur de la colonne ne peut pas être convertie en $target : '
                'elle sera effacée.'
          : 'Aucune des $filled valeurs de la colonne ne peut être convertie '
                'en $target : elles seront effacées.';
    }
    return erased == 1
        ? 'Une valeur sur $filled ne peut pas être convertie en $target : '
              'elle sera effacée.'
        : '$erased valeurs sur $filled ne peuvent pas être converties en '
              '$target : elles seront effacées.';
  }
}
