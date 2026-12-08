import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'column_constraints.dart';
import 'ids.dart';
import 'quantity_unit.dart';
import 'style.dart';

enum ColumnType {
  text,
  number,
  percent,

  /// A number in the unit of its column; entries in another unit of the same
  /// dimension are converted to it.
  quantity,
  date,

  /// A period between two days, or two moments when it has a time.
  event,
  duration,
  singleCategory,
  multiCategory,
  boolean,
  reference,

  /// Its value is computed, never entered.
  formula,
}

/// As seen from the cell.
enum Cardinality {
  /// 1–n relation: each cell points to a single row.
  one,

  /// n–n relation: each cell may point to several rows.
  many,
}

@immutable
final class ReferenceConfig {
  const ReferenceConfig({
    this.targetSheetId,
    this.cardinality = Cardinality.one,
    this.searchColumnIds = const [],
  });

  /// `null` until the relation is configured.
  final SheetId? targetSheetId;
  final Cardinality cardinality;

  /// Columns of the target sheet.
  final List<ColumnId> searchColumnIds;

  ReferenceConfig copyWith({
    SheetId? targetSheetId,
    Cardinality? cardinality,
    List<ColumnId>? searchColumnIds,
  }) => ReferenceConfig(
    targetSheetId: targetSheetId ?? this.targetSheetId,
    cardinality: cardinality ?? this.cardinality,
    searchColumnIds: searchColumnIds ?? this.searchColumnIds,
  );

  @override
  bool operator ==(Object other) =>
      other is ReferenceConfig &&
      other.targetSheetId == targetSheetId &&
      other.cardinality == cardinality &&
      const ListEquality<ColumnId>().equals(
        other.searchColumnIds,
        searchColumnIds,
      );

  @override
  int get hashCode => Object.hash(
    targetSheetId,
    cardinality,
    const ListEquality<ColumnId>().hash(searchColumnIds),
  );
}

/// Named `ColumnDef` to avoid clashing with Flutter's `Column` widget.
@immutable
final class ColumnDef {
  const ColumnDef({
    required this.id,
    required this.sheetId,
    required this.position,
    this.name = '',
    this.type = ColumnType.text,
    this.width = defaultWidth,
    this.reference,
    this.quantityUnit,
    this.style = CellStyle.none,
    this.options = const [],
    this.pillColors = const {},
    this.formula = '',
    this.groupCalc = '',
    this.calcCells = const {},
    this.constraints = ColumnConstraints.none,
  });

  static const double defaultWidth = 120;
  static const double minWidth = 48;
  static const double maxWidth = 480;

  final ColumnId id;
  final SheetId sheetId;

  /// Zero-based.
  final int position;

  /// Empty while the user has not renamed the column.
  final String name;
  final ColumnType type;
  final double width;

  /// Only set for [ColumnType.reference].
  final ReferenceConfig? reference;

  /// Only set for [ColumnType.quantity], and `null` until the unit is chosen.
  final QuantityUnit? quantityUnit;

  final CellStyle style;

  /// Defined categories of a Category column, in the order chosen by the user,
  /// which is also the order of the kanban steps.
  final List<String> options;

  /// The background of the pills that have their own, in 32-bit ARGB: by
  /// category in a Category column, by id of the row of the linked sheet in a
  /// Reference column. The others have the default one.
  final Map<String, int> pillColors;

  /// For example `Quantité × Prix`. Empty for types other than
  /// [ColumnType.formula].
  final String formula;

  /// Content of this column's cell on group rows: a text, or a calculation
  /// starting with `=` that each group evaluates on its own rows.
  final String groupCalc;

  /// Cells of the calc pane, below the grid, by zero-based line number. Same
  /// convention as [groupCalc], but evaluated on the whole table.
  final Map<int, String> calcCells;

  final ColumnConstraints constraints;

  String get letter => columnLetter(position);

  String get label => name.trim().isEmpty ? letter : name.trim();

  ColumnDef copyWith({
    int? position,
    String? name,
    ColumnType? type,
    double? width,
    ReferenceConfig? reference,
    bool clearReference = false,
    QuantityUnit? quantityUnit,
    CellStyle? style,
    List<String>? options,
    Map<String, int>? pillColors,
    String? formula,
    String? groupCalc,
    Map<int, String>? calcCells,
    ColumnConstraints? constraints,
  }) => ColumnDef(
    id: id,
    sheetId: sheetId,
    position: position ?? this.position,
    name: name ?? this.name,
    type: type ?? this.type,
    width: width ?? this.width,
    reference: clearReference ? null : (reference ?? this.reference),
    quantityUnit: quantityUnit ?? this.quantityUnit,
    style: style ?? this.style,
    options: options ?? this.options,
    pillColors: pillColors ?? this.pillColors,
    formula: formula ?? this.formula,
    groupCalc: groupCalc ?? this.groupCalc,
    calcCells: calcCells ?? this.calcCells,
    constraints: constraints ?? this.constraints,
  );

  @override
  bool operator ==(Object other) =>
      other is ColumnDef &&
      other.id == id &&
      other.sheetId == sheetId &&
      other.position == position &&
      other.name == name &&
      other.type == type &&
      other.width == width &&
      other.reference == reference &&
      other.quantityUnit == quantityUnit &&
      other.style == style &&
      other.formula == formula &&
      other.groupCalc == groupCalc &&
      other.constraints == constraints &&
      const MapEquality<int, String>().equals(other.calcCells, calcCells) &&
      const ListEquality<String>().equals(other.options, options) &&
      const MapEquality<String, int>().equals(other.pillColors, pillColors);

  @override
  int get hashCode => Object.hash(
    id,
    sheetId,
    position,
    name,
    type,
    width,
    reference,
    quantityUnit,
    style,
    formula,
    groupCalc,
    constraints,
    const MapEquality<int, String>().hash(calcCells),
    const ListEquality<String>().hash(options),
    const MapEquality<String, int>().hash(pillColors),
  );

  @override
  String toString() => 'ColumnDef($label, $type, #$position)';
}

/// Spreadsheet style (A, B, …, Z, AA, …), from a zero-based index.
String columnLetter(int index) {
  var n = index + 1;
  final buffer = StringBuffer();
  final letters = <int>[];
  while (n > 0) {
    final rem = (n - 1) % 26;
    letters.add(65 + rem);
    n = (n - 1) ~/ 26;
  }
  for (final code in letters.reversed) {
    buffer.writeCharCode(code);
  }
  return buffer.toString();
}
