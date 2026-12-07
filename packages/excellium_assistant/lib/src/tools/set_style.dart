import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

AssistantTool setStyle(WorkbookToolContext context) => AssistantTool(
  name: 'set_style',
  description:
      'Changes how the cells of a column look: the whole column, or only '
      'the cells of the given rows. Only the properties given change. Styling '
      'the whole column also overrides what its cells had of their own for '
      'those properties. Some properties only show on some column types: '
      'bold, italic and underline on text, numbers, quantities, dates, '
      'events, durations and formulas; "number_format" on numbers and formulas; '
      '"decimals" on numbers, quantities and formulas; "boolean_display" on '
      'booleans; "percent_display" on percentages; "duration_display" on durations and formulas giving '
      'durations.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the column.'),
      'rows': ToolSchema.array(
        'Numbers of the rows whose cell to style. Leave it out to style the '
        'whole column.',
        items: {'type': 'integer', 'minimum': 1},
      ),
      'bold': ToolSchema.boolean('Bold text.'),
      'italic': ToolSchema.boolean('Italic text.'),
      'underline': ToolSchema.boolean('Underlined text.'),
      'align': ToolSchema.string(
        'Horizontal alignment.',
        oneOf: _names(TextAlignment.values),
      ),
      'font': ToolSchema.string('Font family.', oneOf: _names(CellFont.values)),
      'font_size': ToolSchema.integer(
        'Font size in points, one of: ${CellStyle.fontSizes.join(', ')}. '
        'The default is ${CellStyle.defaultFontSize}.',
      ),
      'text_color': ToolSchema.string(
        'Color of the text, as "#RRGGBB", or "default" to go back to the '
        'usual color.',
      ),
      'fill_color': ToolSchema.string(
        'Color of the background, as "#RRGGBB", or "default" for none.',
      ),
      'border': ToolSchema.string(
        'Border of the cells.',
        oneOf: _names(CellBorder.values),
      ),
      'wrap': ToolSchema.boolean(
        'Whether a text too long for the cell wraps instead of being cut.',
      ),
      'number_format': ToolSchema.string(
        'How numbers are written: "currency" adds the € symbol.',
        oneOf: _names(NumberDisplay.values),
      ),
      'decimals': ToolSchema.integer(
        'Number of decimals shown, from 0 to ${CellStyle.maxDecimals}, or '
        '-1 to show as many as needed.',
        minimum: -1,
      ),
      'boolean_display': ToolSchema.string(
        'How a boolean is shown.',
        oneOf: _names(BoolDisplay.values),
      ),
      'percent_display': ToolSchema.string(
        'How a percentage is shown: its value, or a progress bar.',
        oneOf: _names(PercentDisplay.values),
      ),
      'duration_display': ToolSchema.object(
        description:
            'How a duration is shown, part by part. Each part is '
            '"whenNotZero" (the default of a part left out), "always" (even '
            'when it is zero) or "hidden": a hidden part is counted in the '
            'next smaller part shown (without the days, 1 j 2 h is written '
            '"26 h"), and what is below the smallest part shown is cut off. '
            'At least one part is shown. With every part "whenNotZero", a '
            'duration is written "1 j 2 h 30 min".',
        properties: {
          for (final part in DurationPart.values)
            part.name: ToolSchema.string(
              'How the ${part.name} are shown.',
              oneOf: _names(DurationPartDisplay.values),
            ),
        },
      ),
    },
    required: ['column_id'],
  ),
  activityLabel: 'Mise en forme',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    final style = _styleFrom(input);
    if (style.isEmpty) {
      throw const ToolRejection('Give at least one style property to change.');
    }

    final rowNumbers = input.optionalList('rows') == null
        ? null
        : input.integers('rows');
    if (rowNumbers == null) {
      await context.service.styleColumn(column, style);
      return {'column_id': column.id.value, 'styled': 'whole column'};
    }

    final sheet = await context.sheet(column.sheetId.value);
    final rows = await context.rowsNumbered(sheet, rowNumbers);
    if (rows.isEmpty) throw const ToolRejection('"rows" is empty.');
    await context.atomically(() async {
      for (final row in rows) {
        await context.service.styleCell(row, column, style);
      }
    });
    return {
      'column_id': column.id.value,
      'styled': 'cells',
      'rows': [for (final row in rows) row.position + 1],
    };
  },
);

List<String> _names(List<Enum> values) => [
  for (final value in values) value.name,
];

final _hexColor = RegExp(r'^#?([0-9a-fA-F]{6})$');

CellStyle _styleFrom(ToolInput input) {
  T? oneOf<T extends Enum>(String property, List<T> values) {
    final name = input.optionalString(property);
    if (name == null) return null;
    for (final value in values) {
      if (value.name == name) return value;
    }
    throw ToolRejection(
      '"$property" must be one of: ${_names(values).join(', ')}.',
    );
  }

  /// In 32-bit ARGB; 0 goes back to the default, as [CellStyle] expects.
  int? color(String property) {
    final text = input.optionalString(property);
    if (text == null) return null;
    if (text == 'default') return 0;
    final hex = _hexColor.firstMatch(text.trim())?.group(1);
    if (hex == null) {
      throw ToolRejection('"$property" must be "#RRGGBB" or "default".');
    }
    return 0xFF000000 | int.parse(hex, radix: 16);
  }

  final fontSize = input.optionalInteger('font_size');
  if (fontSize != null && !CellStyle.fontSizes.contains(fontSize)) {
    throw ToolRejection(
      '"font_size" must be one of: ${CellStyle.fontSizes.join(', ')}.',
    );
  }
  final decimals = input.optionalInteger('decimals');
  if (decimals != null && (decimals < -1 || decimals > CellStyle.maxDecimals)) {
    throw const ToolRejection(
      '"decimals" must be between -1 and ${CellStyle.maxDecimals}.',
    );
  }

  return CellStyle(
    bold: input.optionalBoolean('bold'),
    italic: input.optionalBoolean('italic'),
    underline: input.optionalBoolean('underline'),
    align: oneOf('align', TextAlignment.values),
    font: oneOf('font', CellFont.values),
    fontSize: fontSize,
    textColor: color('text_color'),
    fillColor: color('fill_color'),
    border: oneOf('border', CellBorder.values),
    wrap: input.optionalBoolean('wrap'),
    numberFormat: oneOf('number_format', NumberDisplay.values),
    decimals: decimals,
    boolDisplay: oneOf('boolean_display', BoolDisplay.values),
    percentDisplay: oneOf('percent_display', PercentDisplay.values),
    durationDisplay: _durationDisplayFrom(input),
  );
}

DurationDisplay? _durationDisplayFrom(ToolInput input) {
  final source = input['duration_display'];
  if (source == null) return null;
  if (source is! Map) {
    throw const ToolRejection('"duration_display" must be an object.');
  }
  final parts = ToolInput(source.cast<String, Object?>());
  DurationPartDisplay partDisplay(DurationPart part) {
    final name = parts.optionalString(part.name);
    if (name == null) return DurationPartDisplay.whenNotZero;
    return DurationPartDisplay.values.asNameMap()[name] ??
        (throw ToolRejection(
          '"duration_display.${part.name}" must be one of: '
          '${_names(DurationPartDisplay.values).join(', ')}.',
        ));
  }

  final display = DurationDisplay(
    days: partDisplay(DurationPart.days),
    hours: partDisplay(DurationPart.hours),
    minutes: partDisplay(DurationPart.minutes),
    seconds: partDisplay(DurationPart.seconds),
  );
  if (DurationPart.values.every(
    (part) => display.of(part) == DurationPartDisplay.hidden,
  )) {
    throw const ToolRejection(
      '"duration_display" must show at least one part.',
    );
  }
  return display;
}
