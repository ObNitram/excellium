import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';

/// JSON format specific to this storage engine: another one may choose its own.

String encodeCellValue(CellValue value) => jsonEncode(switch (value) {
  TextValue(:final text) => {'t': 'text', 'v': text},
  NumberValue(:final number) => {'t': 'number', 'v': number},
  DateValue(:final iso) => {'t': 'date', 'v': iso},
  EventValue(:final iso) => {'t': 'event', 'v': iso},
  DurationValue(:final duration) => {
    't': 'duration',
    'v': duration.inMicroseconds,
  },
  CategoryValue(:final categories) => {'t': 'category', 'v': categories},
  BoolValue(:final value) => {'t': 'bool', 'v': value},
  ReferenceValue(:final rowIds) => {
    't': 'reference',
    'v': [for (final id in rowIds) id.value],
  },
});

/// Returns `null` if [source] is not a recognized value, rather than failing
/// the reading of the whole sheet.
CellValue? decodeCellValue(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, Object?>) return null;
  final v = decoded['v'];
  return switch (decoded['t']) {
    'text' when v is String => TextValue(v),
    'number' when v is num => NumberValue(v.toDouble()),
    'date' when v is String => DateValue.tryParseIso(v),
    'event' when v is String => EventValue.tryParseIso(v),
    'duration' when v is int => DurationValue(Duration(microseconds: v)),
    'category' when v is List<Object?> => CategoryValue(v.whereType<String>()),
    'bool' when v is bool => BoolValue(v),
    'reference' when v is List<Object?> => ReferenceValue(
      v.whereType<String>().map(RowId.new),
    ),
    _ => null,
  };
}

String encodeReferenceConfig(ReferenceConfig config) => jsonEncode({
  'target': config.targetSheetId?.value,
  'cardinality': config.cardinality.name,
  'search': [for (final id in config.searchColumnIds) id.value],
});

ReferenceConfig decodeReferenceConfig(String source) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return const ReferenceConfig();
  }
  if (decoded is! Map<String, Object?>) return const ReferenceConfig();
  final target = decoded['target'];
  final search = decoded['search'];
  return ReferenceConfig(
    targetSheetId: target is String ? SheetId(target) : null,
    cardinality:
        Cardinality.values.asNameMap()[decoded['cardinality']] ??
        Cardinality.one,
    searchColumnIds: search is List<Object?>
        ? [for (final id in search.whereType<String>()) ColumnId(id)]
        : const [],
  );
}

/// An unknown type (database written by a newer version) falls back to Text, so
/// that the sheet stays readable.
ColumnType decodeColumnType(String name) =>
    ColumnType.values.asNameMap()[name] ?? ColumnType.text;

String? encodeCellStyle(CellStyle style) => style.isEmpty
    ? null
    : jsonEncode({
        if (style.bold != null) 'bold': style.bold,
        if (style.italic != null) 'italic': style.italic,
        if (style.underline != null) 'underline': style.underline,
        if (style.align != null) 'align': style.align!.name,
        if (style.boolDisplay != null) 'bool': style.boolDisplay!.name,
        if (style.percentDisplay != null) 'percent': style.percentDisplay!.name,
        if (style.durationDisplay != null)
          'duration': style.durationDisplay!.toJson(),
        if (style.font != null) 'font': style.font!.name,
        if (style.fontSize != null) 'size': style.fontSize,
        if (style.textColor != null) 'color': style.textColor,
        if (style.fillColor != null) 'fill': style.fillColor,
        if (style.border != null) 'border': style.border!.name,
        if (style.wrap != null) 'wrap': style.wrap,
        if (style.numberFormat != null) 'number': style.numberFormat!.name,
        if (style.decimals != null) 'decimals': style.decimals,
      });

CellStyle decodeCellStyle(String? source) {
  final map = _decodeMap(source);
  if (map == null) return CellStyle.none;
  bool? flag(String key) => map[key] is bool ? map[key]! as bool : null;
  int? whole(String key) => map[key] is int ? map[key]! as int : null;
  return CellStyle(
    bold: flag('bold'),
    italic: flag('italic'),
    underline: flag('underline'),
    align: TextAlignment.values.asNameMap()[map['align']],
    boolDisplay: BoolDisplay.values.asNameMap()[map['bool']],
    percentDisplay: PercentDisplay.values.asNameMap()[map['percent']],
    durationDisplay: DurationDisplay.fromJson(map['duration']),
    font: CellFont.values.asNameMap()[map['font']],
    fontSize: whole('size'),
    textColor: whole('color'),
    fillColor: whole('fill'),
    border: CellBorder.values.asNameMap()[map['border']],
    wrap: flag('wrap'),
    numberFormat: NumberDisplay.values.asNameMap()[map['number']],
    decimals: whole('decimals'),
  );
}

String? encodeOptions(List<String> options) =>
    options.isEmpty ? null : jsonEncode(options);

List<String> decodeOptions(String? source) {
  if (source == null) return const [];
  try {
    final decoded = jsonDecode(source);
    return decoded is List<Object?>
        ? decoded.whereType<String>().toList()
        : const [];
  } on FormatException {
    return const [];
  }
}

/// Line number → content.
String? encodeCalcCells(Map<int, String> cells) => cells.isEmpty
    ? null
    : jsonEncode({
        for (final entry in cells.entries) '${entry.key}': entry.value,
      });

Map<int, String> decodeCalcCells(String? source) {
  if (source == null) return const {};
  final map = _decodeMap(source);
  if (map == null) return const {};
  return {
    for (final entry in map.entries)
      if (int.tryParse(entry.key) case final index?)
        if (entry.value case final String content) index: content,
  };
}

String? encodeColumnConstraints(ColumnConstraints constraints) =>
    constraints.isEmpty
    ? null
    : jsonEncode({
        if (constraints.notEmpty case final severity?)
          'notEmpty': severity.name,
        if (constraints.unique case final severity?) 'unique': severity.name,
        if (constraints.conditions.isNotEmpty)
          'conditions': [
            for (final condition in constraints.conditions)
              _encodeCondition(condition),
          ],
      });

Map<String, Object?> _encodeCondition(ConstraintCondition condition) => {
  'formula': condition.formula,
  'severity': condition.severity.name,
  if (condition.message.isNotEmpty) 'message': condition.message,
};

/// A constraint that does not read (database written by a newer version) is
/// left out, and so are the minimum and the maximum of earlier versions,
/// which conditions replace.
ColumnConstraints decodeColumnConstraints(String? source) {
  final map = _decodeMap(source);
  if (map == null) return ColumnConstraints.none;
  ConstraintSeverity? severity(Object? name) =>
      ConstraintSeverity.values.asNameMap()[name];

  ConstraintCondition? decodedCondition(Object? source) {
    if (source is! Map<String, Object?>) return null;
    final level = severity(source['severity']);
    final formula = source['formula'];
    if (level == null || formula is! String) return null;
    final message = source['message'];
    return ConstraintCondition(
      formula,
      level,
      message: message is String ? message : '',
    );
  }

  final conditions = map['conditions'];
  return ColumnConstraints(
    notEmpty: severity(map['notEmpty']),
    unique: severity(map['unique']),
    conditions: [
      if (conditions is List<Object?>)
        for (final encoded in conditions) ?decodedCondition(encoded),
    ],
  );
}

String encodeViewSpec(ViewSpec spec) => jsonEncode({
  'layout': spec.layout.kind.name,
  'key': spec.layout.keyColumnId?.value,
  'sort': spec.query.sort == null
      ? null
      : {
          'column': spec.query.sort!.columnId.value,
          'ascending': spec.query.sort!.ascending,
        },
  'filters': {
    for (final entry in spec.query.filters.entries)
      entry.key.value: _encodeFilter(entry.value),
  },
  'hidden': [for (final id in spec.hiddenColumnIds) id.value],
  'group': spec.groupBy?.value,
});

/// An unreadable view falls back to the full view, rather than blocking the
/// sheet.
ViewSpec decodeViewSpec(String source) {
  final map = _decodeMap(source);
  if (map == null) return ViewSpec.full;
  final key = map['key'];
  final sort = map['sort'];
  final filters = map['filters'];
  final hidden = map['hidden'];
  final group = map['group'];
  return ViewSpec(
    groupBy: group is String ? ColumnId(group) : null,
    layout: ViewLayout(
      LayoutKind.values.asNameMap()[map['layout']] ?? LayoutKind.grid,
      key is String ? ColumnId(key) : null,
    ),
    query: RowQuery(
      sort: sort is Map<String, Object?> && sort['column'] is String
          ? SortSpec(
              ColumnId(sort['column']! as String),
              ascending: sort['ascending'] != false,
            )
          : null,
      filters: {
        if (filters is Map<String, Object?>)
          for (final entry in filters.entries)
            ColumnId(entry.key): ?_decodeFilter(entry.value),
      },
    ),
    hiddenColumnIds: hidden is List<Object?>
        ? hidden.whereType<String>().map(ColumnId.new)
        : const [],
  );
}

Map<String, Object?> _encodeFilter(FilterSpec filter) => switch (filter) {
  TextContains(:final query) => {'t': 'text', 'query': query},
  NumberRange(:final min, :final max) => {
    't': 'number',
    'min': min,
    'max': max,
  },
  DateRange(:final from, :final to) => {
    't': 'date',
    'from': from?.iso,
    'to': to?.iso,
  },
  DurationRange(:final min, :final max) => {
    't': 'duration',
    'min': min?.inMicroseconds,
    'max': max?.inMicroseconds,
  },
  CategoryAnyOf(:final categories) => {
    't': 'category',
    'values': categories.toList(),
  },
  BoolIs(:final value) => {'t': 'bool', 'value': value},
  ReferenceAnyOf(:final rowIds) => {
    't': 'reference',
    'values': [for (final id in rowIds) id.value],
  },
};

FilterSpec? _decodeFilter(Object? source) {
  if (source is! Map<String, Object?>) return null;
  double? number(String key) =>
      source[key] is num ? (source[key]! as num).toDouble() : null;
  DateValue? date(String key) => source[key] is String
      ? DateValue.tryParseIso(source[key]! as String)
      : null;
  Duration? duration(String key) =>
      source[key] is int ? Duration(microseconds: source[key]! as int) : null;
  Iterable<String> strings() => source['values'] is List<Object?>
      ? (source['values']! as List<Object?>).whereType<String>()
      : const [];
  return switch (source['t']) {
    'text' when source['query'] is String => TextContains(
      source['query']! as String,
    ),
    'number' => NumberRange(min: number('min'), max: number('max')),
    'date' => DateRange(from: date('from'), to: date('to')),
    'duration' => DurationRange(min: duration('min'), max: duration('max')),
    'category' => CategoryAnyOf(strings()),
    'bool' when source['value'] is bool => BoolIs(source['value']! as bool),
    'reference' => ReferenceAnyOf(strings().map(RowId.new)),
    _ => null,
  };
}

Map<String, Object?>? _decodeMap(String? source) {
  if (source == null) return null;
  try {
    final decoded = jsonDecode(source);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}
