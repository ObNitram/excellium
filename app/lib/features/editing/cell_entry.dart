import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/providers.dart';
import '../grid/grid_providers.dart';
import '../views/view_providers.dart';

/// Vrai pour les types qui se tapent au clavier dans la case elle-même :
/// le texte et le curseur y apparaissent dès qu'elle est sélectionnée.
///
/// Les autres se règlent autrement : pastilles d'une catégorie, case d'un
/// booléen, recherche d'une référence, formule de la colonne.
bool typedInCell(ColumnType type) => switch (type) {
  ColumnType.text ||
  ColumnType.number ||
  ColumnType.percent ||
  ColumnType.date ||
  ColumnType.duration => true,
  ColumnType.singleCategory ||
  ColumnType.multiCategory ||
  ColumnType.boolean ||
  ColumnType.reference ||
  ColumnType.formula => false,
};

/// La saisie en cours dans la cellule sélectionnée ; son état est la raison
/// du refus de la dernière validation, `null` sinon.
final cellEntryProvider = NotifierProvider<CellEntry, CellInputError?>(
  CellEntry.new,
);

/// Le texte tapé est partagé par le champ affiché dans la case et par celui
/// de la barre d'édition : ce qu'on tape dans l'un se voit dans l'autre.
///
/// Entrée valide la saisie et passe à la ligne suivante. Sélectionner autre
/// chose la valide aussi, comme dans un tableur ; Échap l'abandonne.
class CellEntry extends Notifier<CellInputError?> {
  final controller = TextEditingController();

  /// Champ affiché dans la case sélectionnée, quand elle est à l'écran.
  FocusNode? cellField;

  /// Le texte de la cellule tel qu'il a été chargé dans le champ : s'il n'a
  /// pas changé, aucune saisie n'est en cours.
  String _loaded = '';

  @override
  CellInputError? build() {
    ref.onDispose(controller.dispose);
    ref.listen<SelectedCell?>(selectedCellProvider, _follow);
    _load(ref.read(selectedCellProvider));
    return null;
  }

  /// Vrai si du texte a été tapé sans être validé.
  bool get pending => controller.text != _loaded;

  /// Aligne le champ sur la cellule quand la sélection ou sa valeur change.
  void _follow(SelectedCell? previous, SelectedCell? next) {
    final moved =
        previous?.row.id != next?.row.id ||
        previous?.column.id != next?.column.id;
    if (moved && previous != null && pending && _exists(previous)) {
      // Une saisie refusée est abandonnée : la cellule garde sa valeur.
      unawaited(
        ref
            .read(workbookServiceProvider)
            .enterText(previous.row, previous.column, controller.text),
      );
    }
    // La même cellule, à la même valeur : seul autre chose a changé (son
    // style, une autre cellule). Ce qui est en train d'être tapé reste.
    if (!moved && _text(next) == _loaded) return;
    _load(next);
    state = null;
  }

  void _load(SelectedCell? cell) {
    final text = _text(cell);
    _loaded = text;
    if (controller.text == text) return;
    controller.text = text;
    // Une valeur qui vient d'arriver (une date choisie dans le calendrier,
    // une annulation) est sélectionnée : taper la remplace.
    selectAll();
  }

  static String _text(SelectedCell? cell) =>
      cell == null ? '' : cellInputText(cell.row[cell.column.id]);

  /// Vrai si la cellule est toujours dans sa feuille : une ligne ou une
  /// colonne supprimée n'a plus rien à recevoir.
  bool _exists(SelectedCell cell) {
    if (!typedInCell(cell.column.type)) return false;
    final sheetId = cell.row.sheetId;
    final rows = ref.read(rowsProvider(sheetId)).value ?? const [];
    final columns = ref.read(columnsProvider(sheetId)).value ?? const [];
    return rows.any((row) => row.id == cell.row.id) &&
        columns.any((column) => column.id == cell.column.id);
  }

  /// Valide la saisie, tapée dans [field]. Si elle est acceptée, la sélection
  /// passe à la ligne affichée suivante, prête à être remplacée, pour
  /// enchaîner les saisies. Si elle est refusée, le texte reste à corriger.
  Future<void> submit(SelectedCell cell, FocusNode field) async {
    final text = controller.text;
    final error = await ref
        .read(workbookServiceProvider)
        .enterText(cell.row, cell.column, text);
    if (!ref.mounted) return;
    if (error != null) {
      state = error;
      selectAll();
    } else {
      // Validé : quitter la cellule ne l'enregistre pas une seconde fois.
      if (controller.text == text) _loaded = text;
      final rows = ref.read(visibleRowsProvider(cell.row.sheetId));
      final index = rows.indexWhere((row) => row.id == cell.row.id);
      if (index >= 0 && index + 1 < rows.length) {
        ref
            .read(selectionProvider.notifier)
            .select(rows[index + 1].id, cell.column.id, edit: true);
        return;
      }
    }
    field.requestFocus();
  }

  /// Abandonne ce qui a été tapé : le champ reprend la valeur de la cellule.
  void cancel() {
    if (controller.text != _loaded) controller.text = _loaded;
    state = null;
    selectAll();
  }

  /// Sélectionne tout le texte : taper le remplace, comme dans un tableur.
  void selectAll() => controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: controller.text.length,
  );
}
