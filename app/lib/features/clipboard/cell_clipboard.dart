import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/workbook_fields.dart';
import '../editing/cell_entry.dart';
import '../formulas/formula_text.dart';
import '../grid/cell_format.dart';
import '../grid/cell_range.dart';
import '../grid/grid_providers.dart';
import '../schema/schema_providers.dart';
import '../views/view_providers.dart';
import '../workbook/workbook_providers.dart';
import 'system_clipboard.dart';

/// What a paste could not write: the cells whose value makes no sense in the
/// column where it lands, and the columns of the pasted table that would land
/// past the last column shown.
typedef PasteLeftOut = ({int unreadCellCount, int columnsLeftOutCount});

String pasteLeftOutText(PasteLeftOut leftOut) => [
  switch (leftOut.unreadCellCount) {
    0 => null,
    1 =>
      '1 valeur collée n\'a pas de sens dans sa colonne : sa cellule n\'a '
          'pas changé.',
    final count =>
      '$count valeurs collées n\'ont pas de sens dans leur colonne : leurs '
          'cellules n\'ont pas changé.',
  },
  switch (leftOut.columnsLeftOutCount) {
    0 => null,
    1 =>
      'La dernière colonne collée dépasse la dernière colonne de la feuille : '
          'elle n\'a pas été collée.',
    final count =>
      'Les $count dernières colonnes collées dépassent la dernière colonne de '
          'la feuille : elles n\'ont pas été collées.',
  },
].nonNulls.join(' ');

/// The state is what the last paste left out, for the screen to say so; each
/// such paste is a new state, even when it repeats the previous one.
final cellClipboardProvider = NotifierProvider<CellClipboard, PasteLeftOut?>(
  CellClipboard.new,
);

/// Copies, cuts and pastes the selected cells of the grid, as in a
/// spreadsheet: a cell, a range of cells, or the cells of the whole rows or
/// columns selected, in display order.
///
/// A copy goes to the clipboard as text and as an HTML table, for the other
/// applications. A paste reads what a spreadsheet wrote there: see
/// [pastedCells] for what it writes.
class CellClipboard extends Notifier<PasteLeftOut?> {
  /// The cells of the last copy, with the text it put in the clipboard: while
  /// the clipboard still holds that text, a paste writes their exact values
  /// (a number with all its decimals, the rows of a reference) rather than
  /// what their text reads as.
  ({String text, List<List<PastedCell>> cells})? _lastCopy;

  @override
  PasteLeftOut? build() => null;

  @override
  bool updateShouldNotify(PasteLeftOut? previous, PasteLeftOut? next) => true;

  /// Whether the grid shows selected cells, which the commands of the Édition
  /// menu copy, cut and paste into.
  bool get hasSelectedCells => _selectedCells() != null;

  /// Whether Ctrl+C, Ctrl+X and Ctrl+V are for the selected cells rather than
  /// for a text: the keyboard is not in a text field, or it is in the selected
  /// cell, whose text is neither being typed nor edited (after F2 or a click
  /// in it), as in a spreadsheet.
  bool get keysActOnCells {
    if (!hasSelectedCells) return false;
    final focus = FocusManager.instance.primaryFocus;
    if (!WorkbookFields.isInTextField(focus)) return true;
    final entry = ref.read(cellEntryProvider.notifier);
    return identical(focus, entry.cellField) &&
        !entry.editingTextInCell &&
        // No input in progress.
        WorkbookFields.undoesWorkbook(focus);
  }

  /// What a copy of the selected cells puts in the clipboard; `null` without
  /// selected cells.
  ClipboardContent? copy() {
    final selected = _selectedCells();
    if (selected == null) return null;
    final formulas = ref.read(
      sheetFormulasProvider(selected.rows.first.sheetId),
    );
    final table = [
      for (final row in selected.rows)
        [for (final column in selected.columns) _copied(row, column, formulas)],
    ];
    final text = tabSeparatedText([
      for (final row in table)
        [for (final copied in row) copied.cell.shownText],
    ]);
    _lastCopy = (
      text: text,
      cells: [
        for (final row in table) [for (final copied in row) copied.cell],
      ],
    );
    return (
      text: text,
      html: htmlTable([
        for (final row in table)
          [
            for (final copied in row)
              (text: copied.cell.shownText, style: copied.style),
          ],
      ]),
    );
  }

  /// [copy], then empties the selected cells, in one step of the history.
  ///
  /// `null`, and the clipboard keeps what it holds, when they are all empty
  /// already: a key held down cuts again what it has just emptied.
  ClipboardContent? cut() {
    final selected = _selectedCells();
    if (selected == null) return null;
    final hasValueToCut = selected.rows.any(
      (row) => selected.columns.any(
        (column) => column.type != ColumnType.formula && row[column.id] != null,
      ),
    );
    if (!hasValueToCut) return null;
    final content = copy();
    if (content == null) return null;
    unawaited(
      ref
          .read(pendingSavesProvider.notifier)
          .clearCells(selected.rows, selected.columns),
    );
    return content;
  }

  /// Pastes [content] from the top left cell of the selection, in one step of
  /// the history, then selects the cells it reached. Rows are added at the end
  /// of the sheet for a table that goes past the last row shown.
  Future<void> paste(ClipboardContent content) async {
    final shown = _shown();
    final selected = _selectedCells();
    final table = _tableOf(content);
    if (shown == null || selected == null || table.isEmpty) return;
    final firstRow = shown.rows.indexWhere(
      (row) => row.id == selected.rows.first.id,
    );
    final firstColumn = shown.columns.indexWhere(
      (column) => column.id == selected.columns.first.id,
    );
    if (firstRow < 0 || firstColumn < 0) return;
    final rows = shown.rows.sublist(firstRow);
    final columns = shown.columns.sublist(firstColumn);
    // Rows or columns picked here and there do not make a rectangle to fill.
    final selectedRowsAreNeighbours =
        rows[selected.rows.length - 1].id == selected.rows.last.id;
    final selectedColumnsAreNeighbours =
        columns[selected.columns.length - 1].id == selected.columns.last.id;
    final paste = pastedCells(
      table: table,
      rows: rows,
      columns: columns,
      selectedRowCount: selectedRowsAreNeighbours ? selected.rows.length : 1,
      selectedColumnCount: selectedColumnsAreNeighbours
          ? selected.columns.length
          : 1,
      rowPositionsOf: (sheetId) => ref.read(rowPositionsProvider(sheetId)),
    );
    if (paste.shownRowCount == 0 || paste.shownColumnCount == 0) return;

    final selectsCells = switch (ref.read(selectionProvider)) {
      CellSelected() || CellRangeSelected() => true,
      _ => false,
    };
    if (selectsCells && paste.shownRowCount * paste.shownColumnCount > 1) {
      ref
          .read(selectionProvider.notifier)
          .selectCells(
            (rowId: rows.first.id, columnId: columns.first.id),
            (
              rowId: rows[paste.shownRowCount - 1].id,
              columnId: columns[paste.shownColumnCount - 1].id,
            ),
          );
      ref.read(cellRangeKeysProvider).focus?.requestFocus();
    }
    if (paste.unreadCellCount > 0 || paste.columnsLeftOutCount > 0) {
      state = (
        unreadCellCount: paste.unreadCellCount,
        columnsLeftOutCount: paste.columnsLeftOutCount,
      );
    }
    await ref
        .read(pendingSavesProvider.notifier)
        .pasteCells(
          rows.first.sheetId,
          paste.writes,
          addedRows: paste.addedRows,
        );
  }

  /// For the keys outside a browser, and the commands of the Édition menu.
  Future<void> copyToSystemClipboard() async {
    final content = copy();
    if (content != null) await ref.read(systemClipboardProvider).write(content);
  }

  Future<void> cutToSystemClipboard() async {
    final content = cut();
    if (content != null) await ref.read(systemClipboardProvider).write(content);
  }

  Future<void> pasteFromSystemClipboard() async {
    final content = await ref.read(systemClipboardProvider).read();
    if (content != null && ref.mounted) await paste(content);
  }

  /// The rows and the columns the grid shows, in display order: each row
  /// once, even when it is shown in several groups. `null` when the screen
  /// shows something else than the grid of a sheet.
  SelectedCellRange? _shown() {
    final sheet = ref.read(activeSheetProvider);
    if (sheet == null ||
        ref.read(schemaDiagramOpenProvider) ||
        ref.read(viewSpecProvider(sheet.id)).layout.kind != LayoutKind.grid) {
      return null;
    }
    final listed = <RowId>{};
    return (
      rows: [
        for (final row in ref.read(displayedRowsProvider(sheet.id)))
          if (listed.add(row.id)) row,
      ],
      columns: ref.read(visibleColumnsProvider(sheet.id)),
    );
  }

  SelectedCellRange? _selectedCells() {
    final shown = _shown();
    if (shown == null) return null;
    final selection = ref.read(selectionProvider);
    final SelectedCellRange? selected = switch (selection) {
      CellSelected(:final rowId, :final columnId) => (
        rows: [
          for (final row in shown.rows)
            if (row.id == rowId) row,
        ],
        columns: [
          for (final column in shown.columns)
            if (column.id == columnId) column,
        ],
      ),
      CellRangeSelected() => ref.read(selectedCellRangeProvider),
      GridSelection(:final wholeRowIds) when wholeRowIds.isNotEmpty => (
        rows: [
          for (final row in shown.rows)
            if (wholeRowIds.contains(row.id)) row,
        ],
        columns: shown.columns,
      ),
      GridSelection(:final wholeColumnIds) when wholeColumnIds.isNotEmpty => (
        rows: shown.rows,
        columns: [
          for (final column in shown.columns)
            if (wholeColumnIds.contains(column.id)) column,
        ],
      ),
      _ => null,
    };
    return selected == null || selected.rows.isEmpty || selected.columns.isEmpty
        ? null
        : selected;
  }

  /// The cell of [column] in [row] as a copy takes it: its value, the result
  /// of the formula in a Formula column, and its text and style as the grid
  /// shows them.
  ({PastedValue cell, ResolvedStyle style}) _copied(
    SheetRow row,
    ColumnDef column,
    SheetFormulas formulas,
  ) {
    var value = row[column.id];
    // A Formula column is copied as a column of the type of its result.
    var shownAs = column;
    var formulaIsRejected = false;
    if (column.type == ColumnType.formula) {
      formulaIsRejected = formulas.column(column.id).hasError;
      final computed = formulaIsRejected
          ? null
          : computedCell(formulas, column, row);
      value = computed?.value;
      if (computed != null) shownAs = column.copyWith(type: computed.type);
    }
    final style = resolveStyle(column, row, shownAs.type);
    return (
      cell: PastedValue(
        value,
        from: shownAs,
        shownText: formulaIsRejected
            ? (row.isEmpty ? '' : formulaErrorMark)
            : _shownText(value, shownAs, style),
      ),
      style: style,
    );
  }

  String _shownText(CellValue? value, ColumnDef column, ResolvedStyle style) {
    if (value is ReferenceValue) {
      final target = column.reference?.targetSheetId;
      final labels = target == null
          ? const <RowId, String>{}
          : ref.read(rowLabelsProvider(target));
      final inSheetOrder = rowIdsInSheetOrder(
        value.rowIds,
        target == null ? const {} : ref.read(rowPositionsProvider(target)),
      );
      final rowIds = column.reference?.cardinality == Cardinality.many
          ? inSheetOrder
          : inSheetOrder.take(1);
      return [for (final id in rowIds) labels[id] ?? 'Ligne supprimée']
          .join(', ');
    }
    return formatCell(
      value,
      column.type,
      decimals: style.decimals,
      currency:
          column.type == ColumnType.number &&
          style.numberFormat == NumberDisplay.currency,
      quantityUnit: column.quantityUnit,
      durationDisplay: style.durationDisplay,
      categories: column.categories,
      // The grid keeps a duration on one line with non-breaking spaces.
    ).replaceAll(' ', ' ');
  }

  /// The cells [content] brings: those of the last copy made here when the
  /// clipboard still holds it, otherwise the HTML table of a spreadsheet, or
  /// else its tab-separated text.
  List<List<PastedCell>> _tableOf(ClipboardContent content) {
    final lastCopy = _lastCopy;
    if (lastCopy != null &&
        _withUnixLineBreaks(lastCopy.text) ==
            _withUnixLineBreaks(content.text)) {
      return lastCopy.cells;
    }
    final html = content.html;
    final table =
        (html == null ? null : tableOfHtml(html)) ??
        tableOfTabSeparatedText(content.text);
    return [
      for (final row in table) [for (final cell in row) PastedText(cell)],
    ];
  }

  /// Windows gives back the text of the clipboard with its own line breaks.
  static String _withUnixLineBreaks(String text) =>
      text.replaceAll('\r\n', '\n');
}
