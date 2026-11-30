import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import 'column_types.dart';

/// Part of the description of every tool that reads cells.
const String cellValuesReadFormat =
    'Values: a string for text, a number for number and percent cells (12.5 '
    'means 12.5 %), "YYYY-MM-DD" for a date, "H:MM" for a duration, true or '
    'false for a boolean, the name of the category for a single category, a '
    'list of names for several categories, a list of {row, label} naming rows '
    'of the linked sheet for a reference, and null for an empty cell.';

/// Part of the description of every tool that writes cells.
const String cellValuesWrittenFormat =
    'Values: a string for text, a number for number and percent columns (12.5 '
    'means 12.5 %), "YYYY-MM-DD" for a date, "H:MM" for a duration, true or '
    'false for a boolean, the name of the category for a single category, a '
    'list of names for several categories (a new name creates the category), '
    'and null to leave a cell empty. Reference and formula cells cannot be '
    'set.';

/// [type] tells a single category from a list of one. A reference has no JSON
/// form of its own: see `read_rows`.
Object? cellValueToJson(CellValue? value, ColumnType type) => switch (value) {
  null => null,
  TextValue(:final text) => text,
  NumberValue(:final number) =>
    number == number.roundToDouble() && number.abs() < 1e15
        ? number.toInt()
        : number,
  DateValue() => value.iso,
  DurationValue() => cellInputText(value),
  CategoryValue(:final categories) =>
    type == ColumnType.multiCategory ? categories : categories.first,
  BoolValue(:final value) => value,
  ReferenceValue() => null,
};

/// `null` empties the cell. Throws a [ToolRejection] that tells the model what
/// [column] expects.
CellValue? cellValueFromJson(Object? json, ColumnDef column) {
  final type = column.type;
  if (type == ColumnType.reference || type == ColumnType.formula) {
    throw ToolRejection(
      'Column "${column.label}" is a ${columnTypeName(type)} column: its '
      'cells cannot be set.',
    );
  }
  switch (json) {
    case null:
      return null;
    case final num number
        when number.isFinite &&
            (type == ColumnType.number || type == ColumnType.percent):
      return NumberValue(number.toDouble());
    case final bool checked when type == ColumnType.boolean:
      return BoolValue(checked);
    case final List<Object?> names when type == ColumnType.multiCategory:
      final categories = <String>[];
      for (final name in names) {
        if (name is! String) {
          throw ToolRejection(
            'Column "${column.label}" takes a list of category names.',
          );
        }
        final trimmed = name.trim();
        if (trimmed.isNotEmpty && !categories.contains(trimmed)) {
          categories.add(trimmed);
        }
      }
      return categories.isEmpty ? null : CategoryValue(categories);
    case String() || num() || bool():
      return switch (parseCellInput(type, json.toString())) {
        CellInputOk(:final value) => value,
        CellInputRejected() => throw ToolRejection(
          'Column "${column.label}" is a ${columnTypeName(type)} column: '
          '${jsonEncodable(json)} is not ${_expected(type)}.',
        ),
      };
    default:
      throw ToolRejection(
        'Column "${column.label}" is a ${columnTypeName(type)} column: it '
        'takes ${_expected(type)}.',
      );
  }
}

/// Quoted when it is a string, so that the model recognizes what it sent.
String jsonEncodable(Object json) => json is String ? '"$json"' : '$json';

String _expected(ColumnType type) => switch (type) {
  ColumnType.number || ColumnType.percent => 'a number such as 1200.5',
  ColumnType.date => 'a date written "YYYY-MM-DD"',
  ColumnType.duration => 'a duration written "H:MM", such as "1:30"',
  ColumnType.boolean => 'true or false',
  ColumnType.multiCategory => 'a list of category names',
  ColumnType.singleCategory => 'a category name',
  ColumnType.text => 'a string',
  ColumnType.reference ||
  ColumnType.formula => 'a value set in the application',
};
