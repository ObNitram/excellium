import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'cell_value.dart';
import 'ids.dart';
import 'style.dart';

/// Named `SheetRow` to avoid clashing with Flutter's `Row` widget. Cells are
/// indexed by column identifier, so moving or renaming a column does not touch
/// the rows.
@immutable
final class SheetRow {
  SheetRow({
    required this.id,
    required this.sheetId,
    required this.position,
    this.height,
    Map<ColumnId, CellValue> cells = const {},
    Map<ColumnId, CellStyle> styles = const {},
  }) : cells = Map.unmodifiable(cells),
       styles = Map.unmodifiable(styles);

  static const double defaultHeight = 28;
  static const double minHeight = 20;
  static const double maxHeight = 200;

  final RowId id;
  final SheetId sheetId;

  /// Zero-based.
  final int position;

  /// `null` means the default height.
  final double? height;

  /// Only holds non-empty cells.
  final Map<ColumnId, CellValue> cells;

  /// Complement the column style.
  final Map<ColumnId, CellStyle> styles;

  CellValue? operator [](ColumnId columnId) => cells[columnId];

  bool get isEmpty => cells.isEmpty;

  SheetRow copyWith({
    int? position,
    double? height,
    bool clearHeight = false,
    Map<ColumnId, CellValue>? cells,
    Map<ColumnId, CellStyle>? styles,
  }) => SheetRow(
    id: id,
    sheetId: sheetId,
    position: position ?? this.position,
    height: clearHeight ? null : (height ?? this.height),
    cells: cells ?? this.cells,
    styles: styles ?? this.styles,
  );

  /// `null` or an empty style removes the style.
  SheetRow withStyle(ColumnId columnId, CellStyle? style) {
    final next = Map<ColumnId, CellStyle>.of(styles);
    if (style == null || style.isEmpty) {
      next.remove(columnId);
    } else {
      next[columnId] = style;
    }
    return copyWith(styles: next);
  }

  /// `null` empties the cell.
  SheetRow withCell(ColumnId columnId, CellValue? value) {
    final next = Map<ColumnId, CellValue>.of(cells);
    if (value == null) {
      next.remove(columnId);
    } else {
      next[columnId] = value;
    }
    return copyWith(cells: next);
  }

  @override
  bool operator ==(Object other) =>
      other is SheetRow &&
      other.id == id &&
      other.sheetId == sheetId &&
      other.position == position &&
      other.height == height &&
      const MapEquality<ColumnId, CellValue>().equals(other.cells, cells) &&
      const MapEquality<ColumnId, CellStyle>().equals(other.styles, styles);

  @override
  int get hashCode => Object.hash(
    id,
    sheetId,
    position,
    height,
    const MapEquality<ColumnId, CellValue>().hash(cells),
    const MapEquality<ColumnId, CellStyle>().hash(styles),
  );

  @override
  String toString() => 'SheetRow(#$position, $cells)';
}
