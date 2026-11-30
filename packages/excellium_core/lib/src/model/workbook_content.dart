import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'column.dart';
import 'row.dart';
import 'sheet.dart';
import 'view.dart';

/// Independent of the storage engine: this is what gets written to a file and
/// read back from it.
@immutable
final class WorkbookContent {
  WorkbookContent(Iterable<SheetContent> sheets)
    : sheets = List.unmodifiable(sheets);

  /// In tab order.
  final List<SheetContent> sheets;

  @override
  bool operator ==(Object other) =>
      other is WorkbookContent &&
      const ListEquality<SheetContent>().equals(other.sheets, sheets);

  @override
  int get hashCode => const ListEquality<SheetContent>().hash(sheets);
}

@immutable
final class SheetContent {
  SheetContent({
    required this.sheet,
    Iterable<ColumnDef> columns = const [],
    Iterable<SheetRow> rows = const [],
    Iterable<SavedView> views = const [],
  }) : columns = List.unmodifiable(columns),
       rows = List.unmodifiable(rows),
       views = List.unmodifiable(views);

  final Sheet sheet;

  /// In display order.
  final List<ColumnDef> columns;

  final List<SheetRow> rows;

  final List<SavedView> views;

  @override
  bool operator ==(Object other) =>
      other is SheetContent &&
      other.sheet == sheet &&
      const ListEquality<ColumnDef>().equals(other.columns, columns) &&
      const ListEquality<SheetRow>().equals(other.rows, rows) &&
      const ListEquality<SavedView>().equals(other.views, views);

  @override
  int get hashCode => Object.hash(
    sheet,
    const ListEquality<ColumnDef>().hash(columns),
    const ListEquality<SheetRow>().hash(rows),
    const ListEquality<SavedView>().hash(views),
  );
}
