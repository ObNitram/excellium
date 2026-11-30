import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'column.dart';
import 'row.dart';
import 'sheet.dart';
import 'view.dart';

/// Tout le contenu d'un classeur, sous une forme qui ne doit rien au moteur
/// de stockage : c'est ce qu'on écrit dans un fichier, et ce qu'on en relit.
@immutable
final class WorkbookContent {
  WorkbookContent(Iterable<SheetContent> sheets)
    : sheets = List.unmodifiable(sheets);

  /// Les feuilles, dans l'ordre des onglets.
  final List<SheetContent> sheets;

  @override
  bool operator ==(Object other) =>
      other is WorkbookContent &&
      const ListEquality<SheetContent>().equals(other.sheets, sheets);

  @override
  int get hashCode => const ListEquality<SheetContent>().hash(sheets);
}

/// Une feuille et tout ce qu'elle contient.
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

  /// Les colonnes, dans l'ordre d'affichage.
  final List<ColumnDef> columns;

  /// Les lignes, avec leurs cellules et leurs styles.
  final List<SheetRow> rows;

  /// Les vues enregistrées.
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
