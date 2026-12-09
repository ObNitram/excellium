import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

/// The columns whose cells the rows of the grid build: those in view
/// horizontally, and about one more on each side. The other cells are empty
/// room of their width, so that a row that scrolls into view only builds what
/// can be seen of it.
///
/// The rows build again in the frame of the scrolling that brings other
/// columns into view: the margin only spares them when the scrolling goes back
/// and forth, and covers the scrolling corrected while the table is laid out.
@immutable
final class ColumnsInView {
  const ColumnsInView._(this.first, this.last);

  /// [edges] are, from the left of the table, where each column starts, then
  /// where the last one ends.
  factory ColumnsInView.among(
    List<double> edges, {
    required double scrollOffset,
    required double viewportWidth,
  }) {
    const margin = ColumnDef.defaultWidth;
    final left = scrollOffset - margin;
    final right = scrollOffset + viewportWidth + margin;
    final columnCount = edges.length - 1;
    var first = 0;
    while (first < columnCount && edges[first + 1] <= left) {
      first++;
    }
    var last = first - 1;
    while (last + 1 < columnCount && edges[last + 1] < right) {
      last++;
    }
    return ColumnsInView._(first, last);
  }

  final int first;
  final int last;

  bool contains(int columnIndex) => columnIndex >= first && columnIndex <= last;

  @override
  bool operator ==(Object other) =>
      other is ColumnsInView && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);
}

/// The cells of [columns] side by side: [cellOf] builds those that [builds]
/// keeps, and the others are empty room of their width.
List<Widget> cellsInView({
  required List<ColumnDef> columns,
  required bool Function(int columnIndex, ColumnDef column) builds,
  required double Function(ColumnDef column) widthOf,
  required Widget Function(int columnIndex, ColumnDef column) cellOf,
}) {
  final cells = <Widget>[];
  var roomForSkippedColumns = 0.0;
  for (final (index, column) in columns.indexed) {
    if (!builds(index, column)) {
      roomForSkippedColumns += widthOf(column);
      continue;
    }
    if (roomForSkippedColumns > 0) {
      cells.add(SizedBox(width: roomForSkippedColumns));
      roomForSkippedColumns = 0;
    }
    cells.add(cellOf(index, column));
  }
  if (roomForSkippedColumns > 0) {
    cells.add(SizedBox(width: roomForSkippedColumns));
  }
  return cells;
}
