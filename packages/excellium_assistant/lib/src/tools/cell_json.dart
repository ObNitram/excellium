import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

/// Part of the description of every tool that reads cells.
const String cellValuesReadFormat =
    'Values: a string for text, a number for number and percent cells (12.5 '
    'means 12.5 %), a number in the unit of the column for quantity cells '
    '(get_workbook_structure gives it), "YYYY-MM-DD" for a date '
    '("YYYY-MM-DDTHH:MM" for a computed date with a time), '
    '"YYYY-MM-DD/YYYY-MM-DD" for an event over whole days (last day '
    'included), "YYYY-MM-DDTHH:MM/YYYY-MM-DDTHH:MM" for an event with times, '
    '"1 j 2 h 30 min" for a duration (days, hours, minutes and seconds, '
    'the zero parts left out), true or false for a boolean, the name of the category for a '
    'single category, a list of names for several categories, a list of '
    '{row, label} naming rows of the linked sheet for a reference, and null '
    'for an empty cell. A formula cell takes the form of its result: a '
    'number, a date, a string…';

/// Part of the description of every tool that writes cells.
const String cellValuesWrittenFormat =
    'Values: a string for text, a number for number and percent columns (12.5 '
    'means 12.5 %), a number in the unit of the column for a quantity, or a '
    'string with another unit of the same dimension that is converted to it '
    '("3 km" in a column of meters), "YYYY-MM-DD" for a date, '
    '"YYYY-MM-DD/YYYY-MM-DD" for an event over whole days (last day '
    'included), "YYYY-MM-DDTHH:MM/YYYY-MM-DDTHH:MM" for an event with times '
    '(both bounds have a time, or neither), a duration such as '
    '"1 j 2 h 30 min", "90 min", "1,5 h" or "1:30", true or false for a boolean, the name of the category for a '
    'single category, a list of names for several categories (a new name '
    'creates the category), the number of a row of the linked sheet for a '
    'reference (a list of row numbers when the column allows several rows per '
    'cell), and null to leave a cell empty. Formula cells are computed and '
    'cannot be set.';

/// [type] tells a single category from a list of one, and [categories], those
/// of the column, name the ones a cell holds. A reference has no JSON form of
/// its own: see `read_rows`.
Object? cellValueToJson(
  CellValue? value,
  ColumnType type, {
  List<Category> categories = const [],
}) => switch (value) {
  null => null,
  TextValue(:final text) => text,
  NumberValue(:final number) =>
    number == number.roundToDouble() && number.abs() < 1e15
        ? number.toInt()
        : number,
  DateValue() => value.iso,
  EventValue() => value.iso,
  DurationValue() => cellInputText(value),
  CategoryValue() => switch (categoryNamesAmong({
    for (final category in categories) category.id: category,
  }, value)) {
    final names when type == ColumnType.multiCategory => names,
    final names => names.firstOrNull,
  },
  BoolValue(:final value) => value,
  ReferenceValue() => null,
};

/// `null` empties the cell. Throws a [ToolRejection] that tells the model what
/// [column] expects. [linkedSheet] is what a Reference column points to (see
/// `WorkbookToolContext.linkedSheetOf`).
CellValue? cellValueFromJson(
  Object? json,
  ColumnDef column, {
  LinkedSheet? linkedSheet,
}) {
  final type = column.type;
  if (type == ColumnType.formula) {
    throw ToolRejection(
      'Column "${column.label}" is a formula column: its cells are computed '
      'and cannot be set. set_column_formula changes its formula.',
    );
  }
  if (type == ColumnType.reference) {
    return _referenceFromJson(json, column, linkedSheet);
  }
  switch (json) {
    case null:
      return null;
    case final num number
        when number.isFinite &&
            (type == ColumnType.number ||
                type == ColumnType.percent ||
                type == ColumnType.quantity):
      return NumberValue(number.toDouble());
    case final bool checked when type == ColumnType.boolean:
      return BoolValue(checked);
    case final List<Object?> names when type == ColumnType.multiCategory:
      if (names.any((name) => name is! String)) {
        throw ToolRejection(
          'Column "${column.label}" takes a list of category names.',
        );
      }
      return categoryValueNaming(names.cast<String>(), column.categories);
    case String() || num() || bool():
      return switch (parseCellInput(
        type,
        json.toString(),
        quantityUnit: column.quantityUnit,
        categories: column.categories,
      )) {
        CellInputOk(:final value) => value,
        CellInputRejected(:final error) => throw ToolRejection(
          'Column "${column.label}" is ${aColumnOfType(type)}: '
          '${jsonEncodable(json)} is not ${_expected(column)}.'
          '${_rejectedUnit(error, column)}',
        ),
      };
    default:
      throw ToolRejection(
        'Column "${column.label}" is ${aColumnOfType(type)}: it '
        'takes ${_expected(column)}.',
      );
  }
}

/// The rows of the linked sheet are named by their number, alone or in a list.
/// What `read_rows` returns for the cell, a list of {row, label}, is accepted
/// too.
ReferenceValue? _referenceFromJson(
  Object? json,
  ColumnDef column,
  LinkedSheet? linkedSheet,
) {
  if (json == null) return null;
  if (linkedSheet == null) {
    throw ToolRejection(
      'Column "${column.label}" is a reference column that is not linked to '
      'a sheet yet: link it with set_column_reference first.',
    );
  }
  final linkedSheetName = linkedSheet.sheet.name;

  final rowNumbers = <int>[];
  for (final item in json is List<Object?> ? json : [json]) {
    final rowNumber = switch (item) {
      final int number => number,
      final double number when number == number.roundToDouble() =>
        number.toInt(),
      {'row': final int number} => number,
      _ => throw ToolRejection(
        'Column "${column.label}" points to rows of sheet '
        '"$linkedSheetName": it takes the number of one of its rows, or a '
        'list of row numbers.',
      ),
    };
    if (!rowNumbers.contains(rowNumber)) rowNumbers.add(rowNumber);
  }
  if (rowNumbers.isEmpty) return null;
  if (rowNumbers.length > 1 &&
      column.reference?.cardinality != Cardinality.many) {
    throw ToolRejection(
      'Column "${column.label}" takes a single row of sheet '
      '"$linkedSheetName" per cell. set_column_reference can allow several.',
    );
  }

  final rowsByNumber = {
    for (final row in linkedSheet.rows) row.position + 1: row,
  };
  return ReferenceValue([
    for (final rowNumber in rowNumbers)
      switch (rowsByNumber[rowNumber]) {
        null => throw ToolRejection(
          'Sheet "$linkedSheetName" has no row $rowNumber: its rows go from '
          '1 to ${linkedSheet.rows.length}.',
        ),
        // As in the application, which never offers an empty row to pick.
        SheetRow(isEmpty: true) => throw ToolRejection(
          'Row $rowNumber of sheet "$linkedSheetName" is empty: a cell '
          'cannot point to it.',
        ),
        final row => row.id,
      },
  ]);
}

/// Quoted when it is a string, so that the model recognizes what it sent.
String jsonEncodable(Object json) => json is String ? '"$json"' : '$json';

String _expected(ColumnDef column) => switch (column.type) {
  ColumnType.number || ColumnType.percent => 'a number such as 1200.5',
  ColumnType.quantity => switch (column.quantityUnit) {
    final unit? when !unit.convertsTo(_otherUnitOf(unit)) =>
      'a number of ${unit.symbol}',
    final unit? =>
      'a number of ${unit.symbol}, or a string with another unit of '
          '${unit.dimension.name} such as "3 ${_otherUnitOf(unit).symbol}"',
    null => 'a number',
  },
  ColumnType.date => 'a date written "YYYY-MM-DD"',
  ColumnType.event =>
    'an event written "YYYY-MM-DD/YYYY-MM-DD" (whole days, last day '
        'included) or "YYYY-MM-DDTHH:MM/YYYY-MM-DDTHH:MM", ending after it '
        'starts',
  ColumnType.duration =>
    'a duration such as "1 j 2 h 30 min" (days, hours, minutes, seconds), '
        '"90 min", "1,5 h" or "1:30"',
  ColumnType.boolean => 'true or false',
  ColumnType.multiCategory => 'a list of category names',
  ColumnType.singleCategory => 'a category name',
  ColumnType.text => 'a string',
  ColumnType.reference => 'the number of a row of the linked sheet',
  ColumnType.formula => 'nothing: its cells are computed',
};

/// Completes the rejection of a quantity written with a unit.
String _rejectedUnit(CellInputError error, ColumnDef column) => switch (error) {
  CellInputError.unitOfAnotherDimension =>
    ' Its unit measures ${column.quantityUnit?.dimension.name}, and cannot '
        'be converted from that one.',
  CellInputError.unconvertibleUnit =>
    ' Units of ${column.quantityUnit?.dimension.name} do not convert into '
        'one another.',
  CellInputError.quantityUnitNotChosen =>
    ' The column has no unit yet to convert to: give it one with '
        'set_column_unit, or write the number alone.',
  _ => '',
};

QuantityUnit _otherUnitOf(QuantityUnit unit) =>
    unit.dimension.units.firstWhere((other) => other != unit);
