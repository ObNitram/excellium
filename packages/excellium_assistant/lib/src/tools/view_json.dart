import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'category_columns.dart';
import 'column_types.dart';
import 'sheet_reading.dart';

/// Part of the description of what tells the model about a view.
const String filterCriteriaFormat =
    'A filter depends on the type of its column: "contains" (a text) for a '
    'text column; "min" and "max", either or both, for a number, percent, '
    'quantity (in the unit of the column) or formula column (numbers), a '
    'date column ("YYYY-MM-DD"), an event column ("YYYY-MM-DD", keeping '
    'the events that overlap the range, even partly) or a duration '
    'column ("1 j 2 h 30 min", "90 min" or "1:30"); "any_of" (a list of category names) for a category '
    'column; "checked" (true or false) for a boolean column; "linked_rows" '
    '(row numbers of the linked sheet) for a reference column.';

/// How the model reads the way the user looks at a sheet.
Map<String, Object?> viewToJson(ViewSpec view, SheetReading sheet) {
  final sort = view.query.sort;
  return {
    'layout': view.layout.kind.name,
    'sort': sort == null
        ? null
        : {'column_id': sort.columnId.value, 'descending': !sort.ascending},
    'filters': [
      for (final MapEntry(key: columnId, value: filter)
          in view.query.activeFilters.entries)
        {
          'column_id': columnId.value,
          ..._criterionToJson(filter, sheet, columnId),
        },
    ],
    'group_by_column_id': view.groupBy?.value,
    'hidden_column_ids': [
      for (final columnId in view.hiddenColumnIds) columnId.value,
    ],
  };
}

/// What every tool that changes the view answers: the view as it now is, and
/// how many of the filled rows it shows.
Future<Map<String, Object?>> describeViewOf(
  WorkbookToolContext context,
  Sheet sheet,
) async {
  final reading = await SheetReading.load(context, sheet.id);
  final view = context.currentView(sheet.id);
  bool isFilled(SheetRow row) => !row.isEmpty;
  return {
    'sheet_id': sheet.id.value,
    'view': viewToJson(view, reading),
    'shown_row_count': reading.rowsShownIn(view).where(isFilled).length,
    'filled_row_count': reading.rows.where(isFilled).length,
  };
}

Map<String, Object?> _criterionToJson(
  FilterSpec filter,
  SheetReading sheet,
  ColumnId columnId,
) => switch (filter) {
  TextContains(:final query) => {'contains': query},
  NumberRange(:final min, :final max) => {'min': ?min, 'max': ?max},
  DateRange(:final from, :final to) => {'min': ?from?.iso, 'max': ?to?.iso},
  DurationRange(:final min, :final max) => {
    'min': ?_durationText(min),
    'max': ?_durationText(max),
  },
  CategoryAnyOf(:final categoryIds) => {
    'any_of': [
      for (final column in sheet.columns)
        if (column.id == columnId)
          for (final category in column.categories)
            if (categoryIds.contains(category.id)) category.name,
    ],
  },
  BoolIs(:final value) => {'checked': value},
  ReferenceAnyOf(:final rowIds) => {
    'linked_rows': [
      for (final rowId in rowIds) ?sheet.linkedRows[rowId]?.rowNumber,
    ],
  },
};

String? _durationText(Duration? duration) =>
    duration == null ? null : cellInputText(DurationValue(duration));

const List<String> _criterionProperties = [
  'contains',
  'min',
  'max',
  'any_of',
  'checked',
  'linked_rows',
];

/// The filter the model asks for on [column], or `null` when it gives no
/// criterion, which removes the filter. [linkedSheetRows] are the rows of the
/// sheet a Reference column points to.
FilterSpec? filterFromInput(
  ToolInput input,
  ColumnDef column,
  List<SheetRow> linkedSheetRows,
) {
  final given = {
    for (final property in _criterionProperties)
      if (input[property] != null) property,
  };
  if (given.isEmpty) return null;

  final aColumnOfItsType = aColumnOfType(column.type);
  void accept(Set<String> expected, String usage) {
    if (expected.containsAll(given)) return;
    throw ToolRejection(
      'Column "${column.label}" is $aColumnOfItsType: filter it with $usage.',
    );
  }

  CellValue? bound(String property, ColumnType boundType, String expected) {
    final json = input[property];
    if (json == null) return null;
    if (json is String || json is num) {
      if (parseCellInput(boundType, '$json') case CellInputOk(:final value?)) {
        return value;
      }
    }
    throw ToolRejection(
      '"$property" of the filter on column "${column.label}" must be '
      '$expected.',
    );
  }

  switch (column.type) {
    case ColumnType.text:
      accept({'contains'}, '"contains"');
      return TextContains(input.string('contains'));

    case ColumnType.number:
    case ColumnType.percent:
    case ColumnType.quantity:
    case ColumnType.formula:
      accept({'min', 'max'}, '"min" and "max"');
      NumberValue? number(String property) =>
          bound(property, ColumnType.number, 'a number') as NumberValue?;
      return NumberRange(
        min: number('min')?.number,
        max: number('max')?.number,
      );

    case ColumnType.date:
    case ColumnType.event:
      accept({'min', 'max'}, '"min" and "max"');
      DateValue? date(String property) =>
          bound(property, ColumnType.date, 'a date written "YYYY-MM-DD"')
              as DateValue?;
      return DateRange(from: date('min'), to: date('max'));

    case ColumnType.duration:
      accept({'min', 'max'}, '"min" and "max"');
      DurationValue? duration(String property) => bound(
        property,
        ColumnType.duration,
        'a duration such as "1 j 2 h 30 min" or "1:30"',
      ) as DurationValue?;
      return DurationRange(
        min: duration('min')?.duration,
        max: duration('max')?.duration,
      );

    case ColumnType.singleCategory:
    case ColumnType.multiCategory:
      accept({'any_of'}, '"any_of"');
      return CategoryAnyOf([
        for (final name in input.strings('any_of'))
          existingCategoryOf(column, name).id,
      ]);

    case ColumnType.boolean:
      accept({'checked'}, '"checked"');
      return BoolIs(input.optionalBoolean('checked')!);

    case ColumnType.reference:
      accept({'linked_rows'}, '"linked_rows"');
      final rowsByNumber = {
        for (final row in linkedSheetRows) row.position + 1: row.id,
      };
      return ReferenceAnyOf([
        for (final rowNumber in input.integers('linked_rows'))
          rowsByNumber[rowNumber] ??
              (throw ToolRejection(
                'The sheet linked to column "${column.label}" has no row '
                '$rowNumber.',
              )),
      ]);
  }
}
