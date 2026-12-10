import 'package:excellium_core/excellium_core.dart';

/// The typed identifiers of the core are all strings at runtime: without these
/// wrappers, a dragged tab could be dropped on a column header. Each class is
/// only accepted by the matching target.

/// Dragged from a column header, to move the column.
final class ColumnDrag {
  const ColumnDrag(this.id, {required this.movedIds});

  final ColumnId id;

  /// The selected columns shown when [id] is one of them, otherwise [id]
  /// alone.
  final Set<ColumnId> movedIds;
}

final class SheetDrag {
  const SheetDrag(this.id);

  final SheetId id;
}

/// Dragged from the number of a row of the grid, to move the row.
final class GridRowDrag {
  const GridRowDrag(
    this.id, {
    required this.position,
    required this.groupKey,
    required this.movedIds,
  });

  final RowId id;

  /// The selected rows shown in the group of [id] when it is one of them,
  /// otherwise [id] alone.
  final Set<RowId> movedIds;

  /// Among all the rows of the sheet.
  final int position;

  /// That of the group the row is dragged from; `null` without groups.
  final String? groupKey;
}

/// Dragged from a kanban card.
final class RowDrag {
  const RowDrag(this.id);

  final RowId id;
}

/// Dragged from a row placed on the calendar: the row itself, to move it, or
/// the handle at its end, to lengthen or shorten it.
final class CalendarDrag {
  CalendarDrag.move(this.rowId, {required this.placedAtItsTime})
    : movesEnd = false;

  CalendarDrag.end(this.rowId, {required this.placedAtItsTime})
    : movesEnd = true;

  final RowId rowId;

  /// A block of the hours of the week, rather than a bar over its days: where
  /// it is dropped in the hours tells a new time.
  final bool placedAtItsTime;

  final bool movesEnd;

  /// From the first day of the row to the day under the pointer when it was
  /// grabbed, so that this day is the one dropped under the pointer. Set when
  /// a move starts.
  int grabbedDayOffset = 0;
}

/// Dragged from a category of the edit bar.
final class CategoryDrag {
  const CategoryDrag(this.columnId, this.categoryId);

  final ColumnId columnId;
  final String categoryId;
}
