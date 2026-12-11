import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipDecoder, GZipEncoder;

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/quantity_unit.dart';
import '../model/query.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../model/style.dart';
import '../model/view.dart';
import '../model/workbook_content.dart';
import 'constraints_json.dart';
import 'references.dart';

/// The Excellium file format: a whole workbook as JSON, compressed with gzip
/// (`zcat classeur.excellium` shows the JSON).
///
/// ```json
/// {
///   "format": "excellium",
///   "version": 2,
///   "sheets": [
///     {
///       "id": "…", "name": "Tâches",
///       "columns": [{"id": "…", "name": "Budget", "type": "number", …}],
///       "rows": [{"id": "…", "cells": {"<column id>": {"type": "number", "value": 1200}}}],
///       "views": [{"id": "…", "name": "Vue 1", "spec": {…}, "default": true}]
///     }
///   ]
/// }
/// ```
///
/// Lists are in display order. Identifiers are only meaningful inside the file,
/// to link cells, columns, views and references: when the file is opened, the
/// workbook gets new ones.
///
/// Independent of the storage engine, which has its own format.
///
/// Version 2: a category has an identifier, which cells, filters and pill
/// colors cite, and a column lists its `categories` as
/// `{"id": "…", "name": "…"}`. In version 1 they cited its name, and a column
/// listed the names as its `options`.

/// Without the leading dot.
const workbookFileExtension = 'excellium';

const workbookFileVersion = 2;

const _formatName = 'excellium';

enum WorkbookFileProblem {
  notAWorkbook,

  /// The file comes from a newer version of the application.
  newerVersion,

  /// An Excellium file whose content is incomplete or corrupted.
  damaged,
}

final class WorkbookFileException implements Exception {
  const WorkbookFileException(this.problem);

  final WorkbookFileProblem problem;

  @override
  String toString() => 'WorkbookFileException(${problem.name})';
}

/// The JSON repeats the same column identifiers and keys in every cell: gzip
/// makes it about fifteen times smaller.
Uint8List encodeWorkbookFile(WorkbookContent content) =>
    const GZipEncoder().encodeBytes(utf8.encode(encodeWorkbookJson(content)));

/// Also reads the uncompressed JSON that the first versions of the application
/// wrote.
///
/// Throws a [WorkbookFileException] as [decodeWorkbookJson] does, and with
/// [WorkbookFileProblem.damaged] when the compressed data is cut or corrupted.
WorkbookContent decodeWorkbookFile(List<int> bytes) {
  var json = bytes;
  if (_startsWithGzipMagicNumber(bytes)) {
    try {
      json = const GZipDecoder().decodeBytes(bytes, verify: true);
    } on FormatException {
      throw const WorkbookFileException(WorkbookFileProblem.damaged);
    }
  }
  // A file that is not text gives an unreadable text, rejected like anything
  // that is not a workbook.
  return decodeWorkbookJson(utf8.decode(json, allowMalformed: true));
}

bool _startsWithGzipMagicNumber(List<int> bytes) =>
    bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

/// The JSON inside the file, before compression. Without indentation, which
/// made the JSON of a large workbook far longer to read at each opening.
String encodeWorkbookJson(WorkbookContent content) {
  final rowPositions = {
    for (final sheet in content.sheets)
      sheet.sheet.id: {
        for (final (position, row) in sheet.rows.indexed) row.id: position,
      },
  };
  return jsonEncode({
    'format': _formatName,
    'version': workbookFileVersion,
    'sheets': [
      for (final sheet in content.sheets) _encodeSheet(sheet, rowPositions),
    ],
  });
}

/// Throws a [WorkbookFileException] if the file is not an Excellium workbook,
/// comes from a newer version, or does not have at least one sheet with one
/// column. An unreadable detail (a value, a style, a filter) is left out
/// without failing the whole reading.
WorkbookContent decodeWorkbookJson(String source) {
  final Object? root;
  try {
    // Some text editors add a byte order mark at the start of the file.
    root = jsonDecode(
      source.startsWith('\uFEFF') ? source.substring(1) : source,
    );
  } on FormatException {
    throw const WorkbookFileException(WorkbookFileProblem.notAWorkbook);
  }
  if (root is! Map<String, Object?> || root['format'] != _formatName) {
    throw const WorkbookFileException(WorkbookFileProblem.notAWorkbook);
  }
  final version = root['version'];
  if (version is! int || version < 1) {
    throw const WorkbookFileException(WorkbookFileProblem.damaged);
  }
  if (version > workbookFileVersion) {
    throw const WorkbookFileException(WorkbookFileProblem.newerVersion);
  }
  final sheets = [
    for (final (index, sheet) in _maps(root['sheets']).indexed)
      ?_decodeSheet(sheet, index),
  ];
  if (sheets.isEmpty) {
    throw const WorkbookFileException(WorkbookFileProblem.damaged);
  }
  return WorkbookContent(sheets);
}

Map<String, Object?> _encodeSheet(
  SheetContent content,
  Map<SheetId, Map<RowId, int>> rowPositions,
) {
  // Whatever is stored by column (cells, styles, filters) is written in column
  // order, so the file does not depend on the order in which the storage
  // returns it.
  final rank = {
    for (final (index, column) in content.columns.indexed) column.id: index,
  };
  List<T> ordered<T>(Iterable<T> items, ColumnId Function(T item) columnOf) =>
      items.toList()..sort((a, b) {
        final byRank = (rank[columnOf(a)] ?? rank.length).compareTo(
          rank[columnOf(b)] ?? rank.length,
        );
        return byRank != 0
            ? byRank
            : columnOf(a).value.compareTo(columnOf(b).value);
      });
  List<MapEntry<ColumnId, V>> byColumn<V>(Map<ColumnId, V> map) =>
      ordered(map.entries, (entry) => entry.key);
  final definedCategoryIds = {
    for (final column in content.columns)
      column.id: {for (final category in column.categories) category.id},
  };
  final referencedRowPositions = {
    for (final column in content.columns)
      if (column.reference?.targetSheetId case final target?)
        column.id: rowPositions[target] ?? const <RowId, int>{},
  };

  return {
    'id': content.sheet.id.value,
    'name': content.sheet.name,
    'columns': [for (final column in content.columns) _encodeColumn(column)],
    'rows': [
      for (final row in content.rows)
        _encodeRow(row, byColumn, definedCategoryIds, referencedRowPositions),
    ],
    if (content.views.isNotEmpty)
      'views': [
        for (final view in content.views)
          {
            'id': view.id.value,
            'name': view.name,
            'spec': _encodeViewSpec(
              view.spec,
              byColumn,
              ordered(view.spec.hiddenColumnIds, (id) => id),
            ),
            if (view.isDefault) 'default': true,
          },
      ],
  };
}

typedef _ByColumn = List<MapEntry<ColumnId, V>> Function<V>(
  Map<ColumnId, V> map,
);

Map<String, Object?> _encodeColumn(ColumnDef column) => {
  'id': column.id.value,
  if (column.name.isNotEmpty) 'name': column.name,
  'type': column.type.name,
  if (column.width.isFinite) 'width': column.width,
  if (column.reference case final reference?)
    'reference': {
      if (reference.targetSheetId case final target?) 'sheet': target.value,
      'cardinality': reference.cardinality.name,
      if (reference.searchColumnIds.isNotEmpty)
        'search': [for (final id in reference.searchColumnIds) id.value],
    },
  // Kept by a column that is no longer a Quantity column, for the next time.
  if (column.quantityUnit case final unit?) 'unit': unit.name,
  if (!column.style.isEmpty) 'style': _encodeStyle(column.style),
  if (column.categories.isNotEmpty)
    'categories': [
      for (final category in column.categories)
        {'id': category.id, 'name': category.name},
    ],
  // Kept by a column that is no longer a Category or a Reference column, as
  // its categories are.
  if (column.pillColors.isNotEmpty) 'pillColors': column.pillColors,
  if (column.formula.isNotEmpty) 'formula': column.formula,
  if (column.groupCalc.isNotEmpty) 'groupCalc': column.groupCalc,
  if (column.calcCells.isNotEmpty)
    'calcCells': {
      for (final entry in column.calcCells.entries) '${entry.key}': entry.value,
    },
  if (!column.constraints.isEmpty)
    'constraints': columnConstraintsToJson(column.constraints),
};

Map<String, Object?> _encodeRow(
  SheetRow row,
  _ByColumn byColumn,
  Map<ColumnId, Set<String>> definedCategoryIds,
  Map<ColumnId, Map<RowId, int>> referencedRowPositions,
) {
  final cells = {
    for (final entry in byColumn(row.cells))
      entry.key.value: ?_encodeValue(
        entry.value,
        definedCategoryIds[entry.key] ?? const {},
        referencedRowPositions[entry.key] ?? const {},
      ),
  };
  return {
    'id': row.id.value,
    if (row.height case final height? when height.isFinite) 'height': height,
    if (cells.isNotEmpty) 'cells': cells,
    if (row.styles.isNotEmpty)
      'styles': {
        for (final entry in byColumn(row.styles))
          entry.key.value: _encodeStyle(entry.value),
      },
  };
}

/// `null` for a value that JSON cannot represent (an infinite number), and for
/// a Category value that only holds what deleted categories left: the file
/// does not carry the identifiers that [definedCategoryIds] lack.
///
/// A Category or Reference value lists what it holds in the order its cell
/// shows it, the order of [definedCategoryIds] or [referencedRowPositions]:
/// the file does not depend on the identifiers it holds. Without them, the
/// value is written as it is, every identifier in its own order.
Map<String, Object?>? _encodeValue(
  CellValue value,
  Set<String>? definedCategoryIds,
  Map<RowId, int>? referencedRowPositions,
) => switch (value) {
  TextValue(:final text) => {'type': 'text', 'value': text},
  NumberValue(:final number) =>
    number.isFinite ? {'type': 'number', 'value': number} : null,
  DateValue(:final iso) => {'type': 'date', 'value': iso},
  EventValue(:final iso) => {'type': 'event', 'value': iso},
  DurationValue(:final duration) => {
    'type': 'duration',
    'value': duration.inMicroseconds,
  },
  CategoryValue(:final categoryIds) => switch ([
    if (definedCategoryIds == null)
      ...categoryIds
    else
      for (final id in definedCategoryIds)
        if (categoryIds.contains(id)) id,
  ]) {
    [] => null,
    final defined => {'type': 'category', 'value': defined},
  },
  BoolValue(:final value) => {'type': 'bool', 'value': value},
  ReferenceValue(:final rowIds) => {
    'type': 'reference',
    'value': [
      for (final id
          in referencedRowPositions == null
              ? rowIds
              : rowIdsInSheetOrder(rowIds, referencedRowPositions))
        id.value,
    ],
  },
};

Map<String, Object?> _encodeStyle(CellStyle style) => {
  if (style.bold != null) 'bold': style.bold,
  if (style.italic != null) 'italic': style.italic,
  if (style.underline != null) 'underline': style.underline,
  if (style.align != null) 'align': style.align!.name,
  if (style.boolDisplay != null) 'boolDisplay': style.boolDisplay!.name,
  if (style.percentDisplay != null)
    'percentDisplay': style.percentDisplay!.name,
  if (style.durationDisplay != null)
    'durationDisplay': style.durationDisplay!.toJson(),
  if (style.font != null) 'font': style.font!.name,
  if (style.fontSize != null) 'fontSize': style.fontSize,
  if (style.textColor != null) 'textColor': style.textColor,
  if (style.fillColor != null) 'fillColor': style.fillColor,
  if (style.border != null) 'border': style.border!.name,
  if (style.wrap != null) 'wrap': style.wrap,
  if (style.numberFormat != null) 'numberFormat': style.numberFormat!.name,
  if (style.decimals != null) 'decimals': style.decimals,
};

Map<String, Object?> _encodeViewSpec(
  ViewSpec spec,
  _ByColumn byColumn,
  List<ColumnId> hiddenColumnIds,
) => {
  'layout': spec.layout.kind.name,
  if (spec.layout.keyColumnId case final key?) 'keyColumn': key.value,
  if (spec.query.sort case final sort?)
    'sort': {'column': sort.columnId.value, 'ascending': sort.ascending},
  if (spec.query.filters.isNotEmpty)
    'filters': {
      for (final entry in byColumn(spec.query.filters))
        entry.key.value: _encodeFilter(entry.value),
    },
  if (hiddenColumnIds.isNotEmpty)
    'hiddenColumns': [for (final id in hiddenColumnIds) id.value],
  if (spec.groupBy case final group?) 'groupBy': group.value,
};

Map<String, Object?> _encodeFilter(FilterSpec filter) => switch (filter) {
  TextContains(:final query) => {'type': 'text', 'query': query},
  NumberRange(:final min, :final max) => {
    'type': 'number',
    if (min != null && min.isFinite) 'min': min,
    if (max != null && max.isFinite) 'max': max,
  },
  DateRange(:final from, :final to) => {
    'type': 'date',
    if (from != null) 'from': from.iso,
    if (to != null) 'to': to.iso,
  },
  DurationRange(:final min, :final max) => {
    'type': 'duration',
    if (min != null) 'min': min.inMicroseconds,
    if (max != null) 'max': max.inMicroseconds,
  },
  CategoryAnyOf(:final categoryIds) => {
    'type': 'category',
    'values': categoryIds.toList(),
  },
  BoolIs(:final value) => {'type': 'bool', 'value': value},
  ReferenceAnyOf(:final rowIds) => {
    'type': 'reference',
    'values': [for (final id in rowIds) id.value],
  },
};

/// The JSON forms the file gives the parts of a workbook, for what sends them
/// one at a time rather than in a whole file: the edits of a workbook shared
/// with others. Unlike the file, they keep every identifier a value holds, in
/// its own order. A column and a row are written without their sheet nor their
/// position, which the caller writes beside them.
Map<String, Object?> encodeColumnJson(ColumnDef column) =>
    _encodeColumn(column);

/// `null` for a column without an identifier.
ColumnDef? decodeColumnJson(
  Object? source, {
  required SheetId sheetId,
  required int position,
}) => source is Map<String, Object?>
    ? _decodeColumn(source, sheetId, position)
    : null;

/// `null` for a value that JSON cannot represent: an infinite number.
Map<String, Object?>? encodeCellValueJson(CellValue value) =>
    _encodeValue(value, null, null);

/// `null` for an unreadable value.
CellValue? decodeCellValueJson(Object? source) => _decodeValue(source);

Map<String, Object?> encodeCellStyleJson(CellStyle style) =>
    _encodeStyle(style);

CellStyle decodeCellStyleJson(Object? source) => _decodeStyle(source);

Map<String, Object?> encodeViewSpecJson(ViewSpec spec) => _encodeViewSpec(
  spec,
  <V>(map) => map.entries.toList(),
  spec.hiddenColumnIds.toList(),
);

/// An unreadable view falls back to the full view.
ViewSpec decodeViewSpecJson(Object? source) => _decodeViewSpec(source);

/// `null` for an unusable sheet: without an identifier, or without a column.
SheetContent? _decodeSheet(Map<String, Object?> map, int position) {
  final id = map['id'];
  if (id is! String) return null;
  final sheetId = SheetId(id);
  final name = map['name'];
  final columns = [
    for (final (index, column) in _maps(map['columns']).indexed)
      ?_decodeColumn(column, sheetId, index),
  ];
  if (columns.isEmpty) return null;
  return SheetContent(
    sheet: Sheet(
      id: sheetId,
      name: name is String ? name : '',
      position: position,
    ),
    columns: [
      for (final (index, column) in columns.indexed)
        column.copyWith(position: index),
    ],
    rows: [
      for (final (index, row) in [
        for (final row in _maps(map['rows'])) ?_decodeRow(row, sheetId),
      ].indexed)
        row.copyWith(position: index),
    ],
    views: [
      for (final (index, view) in [
        for (final view in _maps(map['views'])) ?_decodeView(view, sheetId),
      ].indexed)
        view.copyWith(position: index),
    ],
  );
}

ColumnDef? _decodeColumn(
  Map<String, Object?> map,
  SheetId sheetId,
  int position,
) {
  final id = map['id'];
  if (id is! String) return null;
  // An unknown type falls back to Text, so that the sheet stays readable.
  final type = ColumnType.values.asNameMap()[map['type']] ?? ColumnType.text;
  final reference = map['reference'];
  final calcCells = map['calcCells'];
  final pillColors = map['pillColors'];
  return ColumnDef(
    id: ColumnId(id),
    sheetId: sheetId,
    position: position,
    name: _string(map['name']),
    type: type,
    width: _number(map['width']) ?? ColumnDef.defaultWidth,
    reference: type != ColumnType.reference
        ? null
        : reference is Map<String, Object?>
        ? ReferenceConfig(
            targetSheetId: reference['sheet'] is String
                ? SheetId(reference['sheet']! as String)
                : null,
            cardinality:
                Cardinality.values.asNameMap()[reference['cardinality']] ??
                Cardinality.one,
            searchColumnIds: [
              for (final id in _strings(reference['search'])) ColumnId(id),
            ],
          )
        : const ReferenceConfig(),
    // An unknown unit is left out: the numbers stay, without a unit.
    quantityUnit: QuantityUnit.values.asNameMap()[map['unit']],
    style: _decodeStyle(map['style']),
    categories: [
      for (final category in _maps(map['categories']))
        if ((category['id'], category['name']) case (
          final String id,
          final String name,
        ))
          Category(id: id, name: name),
      // Version 1.
      for (final name in _strings(map['options']))
        Category.identifiedByItsName(name),
    ],
    pillColors: {
      if (pillColors is Map<String, Object?>)
        for (final MapEntry(:key, :value) in pillColors.entries)
          if (value is int) key: value,
    },
    formula: _string(map['formula']),
    groupCalc: _string(map['groupCalc']),
    calcCells: {
      if (calcCells is Map<String, Object?>)
        for (final entry in calcCells.entries)
          if (int.tryParse(entry.key) case final index? when index >= 0)
            if (entry.value case final String content) index: content,
    },
    constraints: columnConstraintsFromJson(map['constraints']),
  );
}

SheetRow? _decodeRow(Map<String, Object?> map, SheetId sheetId) {
  final id = map['id'];
  if (id is! String) return null;
  final cells = map['cells'];
  final styles = map['styles'];
  return SheetRow(
    id: RowId(id),
    sheetId: sheetId,
    position: 0,
    height: _number(map['height']),
    cells: {
      if (cells is Map<String, Object?>)
        for (final entry in cells.entries)
          ColumnId(entry.key): ?_decodeValue(entry.value),
    },
    styles: {
      if (styles is Map<String, Object?>)
        for (final entry in styles.entries)
          if (_decodeStyle(entry.value) case final style when !style.isEmpty)
            ColumnId(entry.key): style,
    },
  );
}

CellValue? _decodeValue(Object? source) {
  if (source is! Map<String, Object?>) return null;
  final value = source['value'];
  return switch (source['type']) {
    'text' when value is String => TextValue(value),
    'number' when value is num => NumberValue(value.toDouble()),
    'date' when value is String => DateValue.tryParseIso(value),
    'event' when value is String => EventValue.tryParseIso(value),
    'duration' when value is int => DurationValue(
      Duration(microseconds: value),
    ),
    'category' => switch (_strings(value).toList()) {
      [] => null,
      final categoryIds => CategoryValue(categoryIds),
    },
    'bool' when value is bool => BoolValue(value),
    'reference' => switch (_strings(value).toList()) {
      [] => null,
      final ids => ReferenceValue(ids.map(RowId.new)),
    },
    _ => null,
  };
}

CellStyle _decodeStyle(Object? source) {
  if (source is! Map<String, Object?>) return CellStyle.none;
  bool? flag(String key) => source[key] is bool ? source[key]! as bool : null;
  int? whole(String key) => source[key] is int ? source[key]! as int : null;
  return CellStyle(
    bold: flag('bold'),
    italic: flag('italic'),
    underline: flag('underline'),
    align: TextAlignment.values.asNameMap()[source['align']],
    boolDisplay: BoolDisplay.values.asNameMap()[source['boolDisplay']],
    percentDisplay: PercentDisplay.values.asNameMap()[source['percentDisplay']],
    durationDisplay: DurationDisplay.fromJson(source['durationDisplay']),
    font: CellFont.values.asNameMap()[source['font']],
    fontSize: whole('fontSize'),
    textColor: whole('textColor'),
    fillColor: whole('fillColor'),
    border: CellBorder.values.asNameMap()[source['border']],
    wrap: flag('wrap'),
    numberFormat: NumberDisplay.values.asNameMap()[source['numberFormat']],
    decimals: whole('decimals'),
  );
}

SavedView? _decodeView(Map<String, Object?> map, SheetId sheetId) {
  final id = map['id'];
  final name = map['name'];
  if (id is! String || name is! String) return null;
  return SavedView(
    id: ViewId(id),
    sheetId: sheetId,
    name: name,
    position: 0,
    spec: _decodeViewSpec(map['spec']),
    isDefault: map['default'] == true,
  );
}

/// An unreadable view falls back to the full view.
ViewSpec _decodeViewSpec(Object? source) {
  if (source is! Map<String, Object?>) return ViewSpec.full;
  final key = source['keyColumn'];
  final sort = source['sort'];
  final filters = source['filters'];
  final group = source['groupBy'];
  return ViewSpec(
    layout: ViewLayout(
      LayoutKind.values.asNameMap()[source['layout']] ?? LayoutKind.grid,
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
    hiddenColumnIds: _strings(source['hiddenColumns']).map(ColumnId.new),
    groupBy: group is String ? ColumnId(group) : null,
  );
}

FilterSpec? _decodeFilter(Object? source) {
  if (source is! Map<String, Object?>) return null;
  DateValue? date(String key) => source[key] is String
      ? DateValue.tryParseIso(source[key]! as String)
      : null;
  Duration? duration(String key) =>
      source[key] is int ? Duration(microseconds: source[key]! as int) : null;
  return switch (source['type']) {
    'text' when source['query'] is String => TextContains(
      source['query']! as String,
    ),
    'number' => NumberRange(
      min: _number(source['min']),
      max: _number(source['max']),
    ),
    'date' => DateRange(from: date('from'), to: date('to')),
    'duration' => DurationRange(min: duration('min'), max: duration('max')),
    'category' => CategoryAnyOf(_strings(source['values'])),
    'bool' when source['value'] is bool => BoolIs(source['value']! as bool),
    'reference' => ReferenceAnyOf(_strings(source['values']).map(RowId.new)),
    _ => null,
  };
}

Iterable<Map<String, Object?>> _maps(Object? source) => source is List<Object?>
    ? source.whereType<Map<String, Object?>>()
    : const [];

Iterable<String> _strings(Object? source) =>
    source is List<Object?> ? source.whereType<String>() : const [];

String _string(Object? source) => source is String ? source : '';

double? _number(Object? source) =>
    source is num && source.isFinite ? source.toDouble() : null;
