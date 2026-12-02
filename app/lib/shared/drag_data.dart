import 'package:excellium_core/excellium_core.dart';

/// The typed identifiers of the core are all strings at runtime: without these
/// wrappers, a dragged tab could be dropped on a column header. Each class is
/// only accepted by the matching target.

final class ColumnDrag {
  const ColumnDrag(this.id);

  final ColumnId id;
}

final class SheetDrag {
  const SheetDrag(this.id);

  final SheetId id;
}

/// Dragged from a kanban card or a calendar label.
final class RowDrag {
  const RowDrag(this.id);

  final RowId id;
}

/// Dragged from a category of the edit bar.
final class CategoryDrag {
  const CategoryDrag(this.columnId, this.category);

  final ColumnId columnId;
  final String category;
}
