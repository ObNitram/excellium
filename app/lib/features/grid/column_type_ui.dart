import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_icons.dart';
import '../workbook/workbook_providers.dart';
import 'grid_providers.dart';

extension ColumnTypeUi on ColumnType {
  String get label => switch (this) {
    ColumnType.text => 'Texte',
    ColumnType.number => 'Nombre',
    ColumnType.percent => 'Pourcentage',
    ColumnType.quantity => 'Quantité',
    ColumnType.date => 'Date',
    ColumnType.event => 'Événement',
    ColumnType.duration => 'Durée',
    ColumnType.singleCategory => 'Catégorie unique',
    ColumnType.multiCategory => 'Catégorie multiple',
    ColumnType.boolean => 'Booléen',
    ColumnType.reference => 'Référence',
    ColumnType.formula => 'Formule',
  };

  AppIconData get icon => switch (this) {
    ColumnType.text => AppIcons.text,
    ColumnType.number => AppIcons.number,
    ColumnType.percent => AppIcons.percent,
    ColumnType.quantity => AppIcons.quantity,
    ColumnType.date => AppIcons.date,
    ColumnType.event => AppIcons.event,
    ColumnType.duration => AppIcons.duration,
    ColumnType.singleCategory => AppIcons.singleCategory,
    ColumnType.multiCategory => AppIcons.multiCategory,
    ColumnType.boolean => AppIcons.boolean,
    ColumnType.reference => AppIcons.reference,
    ColumnType.formula => AppIcons.formula,
  };

  /// Example of value, shown to the right of the type in the column menu.
  String get hint => switch (this) {
    ColumnType.text => 'Abc',
    ColumnType.number => '123',
    ColumnType.percent => '12,5 %',
    ColumnType.quantity => '3,5 km',
    ColumnType.date => '31/12/2026',
    ColumnType.event => '01/12 – 03/12',
    ColumnType.duration => '1 h 30 min',
    ColumnType.singleCategory => 'Une valeur',
    ColumnType.multiCategory => 'Plusieurs',
    ColumnType.boolean => 'Vrai / Faux',
    ColumnType.reference => 'Autre feuille',
    ColumnType.formula => 'A × B',
  };

  bool get placesRowsOnCalendar =>
      this == ColumnType.date || this == ColumnType.event;

  bool get isCategory =>
      this == ColumnType.singleCategory || this == ColumnType.multiCategory;

  /// Whether values of this type are text that can be bold, italic or
  /// underlined.
  bool get hasTextStyle => switch (this) {
    ColumnType.text ||
    ColumnType.number ||
    ColumnType.percent ||
    ColumnType.quantity ||
    ColumnType.date ||
    ColumnType.event ||
    ColumnType.duration ||
    ColumnType.formula => true,
    _ => false,
  };
}

/// "Quantité (km)" for a Quantity column whose unit is chosen, "Référence
/// (Contacts)" for a Reference column linked to [linkedSheetName], "Formule
/// (Durée)" for a Formula column whose formula gives [formulaUnit]; otherwise
/// the label of its type.
String columnTypeLabel(
  ColumnDef column, {
  FormulaUnit? formulaUnit,
  String? linkedSheetName,
}) => switch (column) {
  ColumnDef(type: ColumnType.quantity, quantityUnit: final unit?) =>
    quantityTypeLabel(unit),
  ColumnDef(type: ColumnType.reference) when linkedSheetName != null =>
    '${ColumnType.reference.label} ($linkedSheetName)',
  ColumnDef(type: ColumnType.formula) when formulaUnit != null =>
    '${ColumnType.formula.label} (${formulaUnitLabel(formulaUnit)})',
  _ => column.type.label,
};

String quantityTypeLabel(QuantityUnit unit) =>
    '${ColumnType.quantity.label} (${unit.symbol})';

/// [columnTypeLabel], with what a Formula column gives as its formula is now,
/// and the name a linked sheet has now.
String watchedColumnTypeLabel(WidgetRef ref, ColumnDef column) =>
    columnTypeLabel(
      column,
      formulaUnit: column.type == ColumnType.formula
          ? ref.watch(
              formulaResultUnitProvider((
                sheetId: column.sheetId,
                columnId: column.id,
              )),
            )
          : null,
      linkedSheetName: switch (column) {
        ColumnDef(
          type: ColumnType.reference,
          reference: ReferenceConfig(:final targetSheetId?),
        ) =>
          ref.watch(
            sheetsProvider.select(
              (sheets) => sheets.value
                  ?.where((sheet) => sheet.id == targetSheetId)
                  .firstOrNull
                  ?.name,
            ),
          ),
        _ => null,
      },
    );

/// Named as the column types that hold such values: "Durée".
String formulaUnitLabel(FormulaUnit unit, {bool keepsTheTimeOfDay = false}) =>
    switch (unit) {
      FormulaUnit.date when keepsTheTimeOfDay => 'Date et heure',
      _ => columnTypeOfFormulaResult(unit).label,
    };

/// The type [column] is displayed and styled as: a Formula column takes that
/// of its result as its formula is now (a percentage gets a progress bar, as
/// in a Percent column), and keeps its own while its formula gives nothing.
ColumnType watchedDisplayedColumnType(WidgetRef ref, ColumnDef column) {
  if (column.type != ColumnType.formula) return column.type;
  final resultUnit = ref.watch(
    formulaResultUnitProvider((sheetId: column.sheetId, columnId: column.id)),
  );
  return resultUnit == null
      ? ColumnType.formula
      : columnTypeOfFormulaResult(resultUnit);
}

/// Falls back to "Colonne A" when the column has no name.
String columnTitle(ColumnDef column) => column.name.trim().isEmpty
    ? 'Colonne ${column.letter}'
    : column.name.trim();
