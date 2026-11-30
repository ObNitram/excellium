import 'dart:convert';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/query.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../model/style.dart';
import '../model/view.dart';
import '../model/workbook_content.dart';

/// Le format de fichier d'Excellium : un classeur entier en JSON.
///
/// ```json
/// {
///   "format": "excellium",
///   "version": 1,
///   "sheets": [
///     {
///       "id": "…", "name": "Tâches",
///       "columns": [{"id": "…", "name": "Budget", "type": "number", …}],
///       "rows": [{"id": "…", "cells": {"<id de colonne>": {"type": "number", "value": 1200}}}],
///       "views": [{"id": "…", "name": "Vue 1", "spec": {…}}]
///     }
///   ]
/// }
/// ```
///
/// L'ordre des listes est celui de l'affichage. Les identifiants ne servent
/// qu'à l'intérieur du fichier, pour relier cellules, colonnes, vues et
/// références : à l'ouverture, le classeur en reçoit de nouveaux.
///
/// Ce format est indépendant du moteur de stockage, qui a le sien.

/// Extension des fichiers, sans le point.
const workbookFileExtension = 'excellium';

/// Version du format écrite par cette version du logiciel.
const workbookFileVersion = 1;

const _formatName = 'excellium';

/// Pourquoi un fichier n'a pas pu être lu.
enum WorkbookFileProblem {
  /// Ce n'est pas un fichier Excellium.
  notAWorkbook,

  /// Le fichier vient d'une version plus récente du logiciel.
  newerVersion,

  /// C'est un fichier Excellium, mais son contenu est incomplet ou abîmé.
  damaged,
}

/// Levée par [decodeWorkbookFile] quand le fichier n'est pas lisible.
final class WorkbookFileException implements Exception {
  const WorkbookFileException(this.problem);

  final WorkbookFileProblem problem;

  @override
  String toString() => 'WorkbookFileException(${problem.name})';
}

/// Écrit [content] au format de fichier d'Excellium.
String encodeWorkbookFile(WorkbookContent content) =>
    const JsonEncoder.withIndent(' ').convert({
      'format': _formatName,
      'version': workbookFileVersion,
      'sheets': [for (final sheet in content.sheets) _encodeSheet(sheet)],
    });

/// Relit un fichier écrit par [encodeWorkbookFile].
///
/// Le fichier est refusé ([WorkbookFileException]) s'il n'est pas un classeur
/// Excellium, s'il vient d'une version plus récente, ou s'il n'a pas au moins
/// une feuille avec une colonne. Un détail illisible (une valeur, un style,
/// un filtre) est en revanche laissé de côté sans faire échouer la lecture.
WorkbookContent decodeWorkbookFile(String source) {
  final Object? root;
  try {
    // Certains éditeurs de texte ajoutent une marque en tête de fichier.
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

// ---------------------------------------------------------------- Écriture

Map<String, Object?> _encodeSheet(SheetContent content) {
  // Ce qui est rangé par colonne (cellules, styles, filtres) est écrit dans
  // l'ordre des colonnes : le fichier ne dépend pas de l'ordre dans lequel
  // le stockage rend ces éléments.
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

  return {
    'id': content.sheet.id.value,
    'name': content.sheet.name,
    'columns': [for (final column in content.columns) _encodeColumn(column)],
    'rows': [for (final row in content.rows) _encodeRow(row, byColumn)],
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
          },
      ],
  };
}

/// Les entrées d'une table rangée par colonne, dans l'ordre des colonnes.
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
  if (!column.style.isEmpty) 'style': _encodeStyle(column.style),
  if (column.options.isNotEmpty) 'options': column.options,
  if (column.formula.isNotEmpty) 'formula': column.formula,
  if (column.groupCalc.isNotEmpty) 'groupCalc': column.groupCalc,
  if (column.calcCells.isNotEmpty)
    'calcCells': {
      for (final entry in column.calcCells.entries) '${entry.key}': entry.value,
    },
};

Map<String, Object?> _encodeRow(SheetRow row, _ByColumn byColumn) {
  final cells = {
    for (final entry in byColumn(row.cells))
      entry.key.value: ?_encodeValue(entry.value),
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

/// `null` pour une valeur que JSON ne sait pas écrire (un nombre infini).
Map<String, Object?>? _encodeValue(CellValue value) => switch (value) {
  TextValue(:final text) => {'type': 'text', 'value': text},
  NumberValue(:final number) =>
    number.isFinite ? {'type': 'number', 'value': number} : null,
  DateValue(:final iso) => {'type': 'date', 'value': iso},
  // En microsecondes.
  DurationValue(:final duration) => {
    'type': 'duration',
    'value': duration.inMicroseconds,
  },
  CategoryValue(:final categories) => {'type': 'category', 'value': categories},
  BoolValue(:final value) => {'type': 'bool', 'value': value},
  ReferenceValue(:final rowIds) => {
    'type': 'reference',
    'value': [for (final id in rowIds) id.value],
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
  CategoryAnyOf(:final categories) => {
    'type': 'category',
    'values': categories.toList(),
  },
  BoolIs(:final value) => {'type': 'bool', 'value': value},
  ReferenceAnyOf(:final rowIds) => {
    'type': 'reference',
    'values': [for (final id in rowIds) id.value],
  },
};

// ----------------------------------------------------------------- Lecture

/// `null` pour une feuille inutilisable : sans identifiant, ou sans colonne.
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
  // Type inconnu : on retombe sur Texte, pour que la feuille reste lisible.
  final type = ColumnType.values.asNameMap()[map['type']] ?? ColumnType.text;
  final reference = map['reference'];
  final calcCells = map['calcCells'];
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
    style: _decodeStyle(map['style']),
    options: _strings(map['options']).toList(),
    formula: _string(map['formula']),
    groupCalc: _string(map['groupCalc']),
    calcCells: {
      if (calcCells is Map<String, Object?>)
        for (final entry in calcCells.entries)
          if (int.tryParse(entry.key) case final index? when index >= 0)
            if (entry.value case final String content) index: content,
    },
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
    'duration' when value is int => DurationValue(
      Duration(microseconds: value),
    ),
    'category' => switch (_strings(value).toList()) {
      [] => null,
      final categories => CategoryValue(categories),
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
  );
}

/// Une vue illisible redevient la vue complète.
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

// ------------------------------------------------------------ Petits outils

Iterable<Map<String, Object?>> _maps(Object? source) => source is List<Object?>
    ? source.whereType<Map<String, Object?>>()
    : const [];

Iterable<String> _strings(Object? source) =>
    source is List<Object?> ? source.whereType<String>() : const [];

String _string(Object? source) => source is String ? source : '';

double? _number(Object? source) =>
    source is num && source.isFinite ? source.toDouble() : null;
