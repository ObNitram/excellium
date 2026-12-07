import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show immutable;

import '../grid/column_type_ui.dart';

/// The workbook seen as a database schema: each sheet is a table, each column
/// an attribute, and each Reference column linked to a sheet an association
/// between two tables.
@immutable
final class WorkbookSchema {
  WorkbookSchema(
    Iterable<SchemaTable> tables, {
    Map<ColumnId, FormulaUnit> formulaResultUnits = const {},
  }) : tables = List.unmodifiable(tables),
       formulaResultUnits = Map.unmodifiable(formulaResultUnits);

  /// In tab order.
  final List<SchemaTable> tables;

  /// What each Formula column gives, when its formula is filled and accepted.
  final Map<ColumnId, FormulaUnit> formulaResultUnits;

  /// A Reference column that is not linked yet, or whose sheet is gone, is
  /// only an attribute.
  late final List<SchemaLink> links = [
    for (final table in tables)
      for (final (index, column) in table.columns.indexed)
        if (column.reference?.targetSheetId case final linkedSheetId?
            when column.type == ColumnType.reference &&
                tables.any((other) => other.sheet.id == linkedSheetId))
          SchemaLink(
            from: table.sheet.id,
            attributeIndex: index,
            to: linkedSheetId,
            cardinality: column.reference!.cardinality,
          ),
  ];

  SchemaTable? table(SheetId sheetId) {
    for (final table in tables) {
      if (table.sheet.id == sheetId) return table;
    }
    return null;
  }

  /// The type of an attribute, in the UML way: for a reference, the linked
  /// table and how many of its rows a cell may hold.
  String typeLabel(ColumnDef column) {
    if (column.type != ColumnType.reference) {
      return columnTypeLabel(
        column,
        formulaUnit: formulaResultUnits[column.id],
      );
    }
    final linked = switch (column.reference?.targetSheetId) {
      null => null,
      final linkedSheetId => table(linkedSheetId),
    };
    if (linked == null) return 'Référence (non liée)';
    return '${linked.sheet.name} '
        '[${multiplicityOfLinkedRows(column.reference!.cardinality)}]';
  }
}

@immutable
final class SchemaTable {
  SchemaTable(this.sheet, Iterable<ColumnDef> columns)
    : columns = List.unmodifiable(columns);

  final Sheet sheet;

  /// In display order.
  final List<ColumnDef> columns;
}

/// From a Reference column to the sheet it is linked to.
@immutable
final class SchemaLink {
  const SchemaLink({
    required this.from,
    required this.attributeIndex,
    required this.to,
    required this.cardinality,
  });

  final SheetId from;

  /// Position of the column among those of [from].
  final int attributeIndex;
  final SheetId to;
  final Cardinality cardinality;
}

/// UML multiplicity at the end of the linked table: a cell holds no row or
/// one, or any number of them.
String multiplicityOfLinkedRows(Cardinality cardinality) =>
    switch (cardinality) {
      Cardinality.one => '0..1',
      Cardinality.many => '*',
    };

/// UML multiplicity at the end of the table that holds the column: any number
/// of its rows may point to the same linked row.
const String multiplicityOfReferringRows = '*';
