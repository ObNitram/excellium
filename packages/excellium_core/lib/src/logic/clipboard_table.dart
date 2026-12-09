import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'style.dart';

/// A cell of a table read from the clipboard, as another application wrote
/// it.
final class ClipboardCell {
  const ClipboardCell(this.text, {this.number});

  static const empty = ClipboardCell('');

  /// As the application it comes from showed it.
  final String text;

  /// The number [text] shows, when the table gives it: a spreadsheet writes
  /// `1 234,50 €`, or `1,234.50`, for 1234.5. As in a spreadsheet, a
  /// percentage is a fraction: 0.5 for `50 %`.
  final double? number;

  @override
  String toString() =>
      number == null ? 'ClipboardCell($text)' : 'ClipboardCell($text, $number)';
}

/// [table] as tab-separated values, the one format every spreadsheet reads
/// and writes: a tab between two cells, a line break between two rows. A cell
/// that holds one of them is written in quotes, its own quotes doubled.
String tabSeparatedText(List<List<String>> table) =>
    [for (final row in table) row.map(_tabSeparatedField).join('\t')]
        .join('\n');

String _tabSeparatedField(String text) =>
    text.contains(_tabOrLineBreak) || text.startsWith('"')
    ? '"${text.replaceAll('"', '""')}"'
    : text;

final _tabOrLineBreak = RegExp('[\t\n\r]');

/// Inverse of [tabSeparatedText]. The rows have as many cells as their text
/// gives them: one for a text without tabs.
List<List<ClipboardCell>> tableOfTabSeparatedText(String text) {
  final rows = <List<ClipboardCell>>[];
  var row = <ClipboardCell>[];
  final field = StringBuffer();
  void endField() {
    row.add(ClipboardCell(field.toString()));
    field.clear();
  }

  void endRow() {
    endField();
    rows.add(row);
    row = [];
  }

  var index = 0;
  var atStartOfField = true;
  while (index < text.length) {
    final character = text[index];
    if (atStartOfField && character == '"') {
      final closingQuote = _closingQuoteIndex(text, index + 1);
      if (closingQuote != null) {
        field.write(
          text.substring(index + 1, closingQuote).replaceAll('""', '"'),
        );
        index = closingQuote + 1;
        atStartOfField = false;
        continue;
      }
    }
    atStartOfField = false;
    switch (character) {
      case '\t':
        endField();
        atStartOfField = true;
      case '\r':
        // Windows ends its lines with both.
        if (index + 1 < text.length && text[index + 1] == '\n') index++;
        endRow();
        atStartOfField = true;
      case '\n':
        endRow();
        atStartOfField = true;
      default:
        field.write(character);
    }
    index++;
  }
  // Excel ends its text with a line break, which starts no row.
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// The index of the quote that closes the field whose content starts at
/// [start]: the first one that is not doubled. `null` without one.
int? _closingQuoteIndex(String text, int start) {
  var index = start;
  while (index < text.length) {
    if (text[index] == '"') {
      final isDoubled = index + 1 < text.length && text[index + 1] == '"';
      if (!isDoubled) return index;
      index++;
    }
    index++;
  }
  return null;
}

/// A cell as [htmlTable] writes it: its [text], as its cell shows it, and
/// what of its [style] a table says.
typedef HtmlTableCell = ({String text, ResolvedStyle style});

/// [table] as an HTML table, which spreadsheets, word processors and mail
/// applications read with its formatting: bold, italic, underline, colors and
/// alignment.
String htmlTable(List<List<HtmlTableCell>> table) {
  final html = StringBuffer('<table>');
  for (final row in table) {
    html.write('<tr>');
    for (final (:text, :style) in row) {
      html
        ..write('<td style="${_cssOf(style)}">')
        ..write(_htmlEscape.convert(text).replaceAll('\n', '<br>'))
        ..write('</td>');
    }
    html.write('</tr>');
  }
  html.write('</table>');
  return html.toString();
}

const _htmlEscape = HtmlEscape(HtmlEscapeMode.element);

String _cssOf(ResolvedStyle style) => [
  'text-align:${style.align.name}',
  if (style.bold) 'font-weight:bold',
  if (style.italic) 'font-style:italic',
  if (style.underline) 'text-decoration:underline',
  if (style.textColor case final color?) 'color:${_cssColor(color)}',
  if (style.fillColor case final color?) 'background-color:${_cssColor(color)}',
].join(';');

/// [argb] without its opacity: `#1a2b3c`.
String _cssColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// The first table of [html], as a spreadsheet or a browser puts it in the
/// clipboard next to the text. `null` when [html] holds no table: the text
/// then says as much.
///
/// A cell merged over several columns or rows fills the first of them, and
/// leaves the others empty.
List<List<ClipboardCell>>? tableOfHtml(String html) {
  final document = html_parser.parse(html);
  final table = document.querySelector('table');
  if (table == null) {
    // Google Sheets writes a single cell without its table.
    final single = document.querySelector('[$_sheetsValueAttribute]');
    return single == null
        ? null
        : [
            [_cellOf(single)],
          ];
  }
  final rows = <List<ClipboardCell>>[];
  final columnsTakenFromAbove = <int, Set<int>>{};
  final tableRows = table
      .querySelectorAll('tr')
      .where((row) => _closestTable(row) == table);
  for (final (rowIndex, tableRow) in tableRows.indexed) {
    final takenFromAbove = columnsTakenFromAbove[rowIndex] ?? const <int>{};
    final cells = <ClipboardCell>[];
    for (final cell in tableRow.children) {
      if (cell.localName != 'td' && cell.localName != 'th') continue;
      while (takenFromAbove.contains(cells.length)) {
        cells.add(ClipboardCell.empty);
      }
      final firstColumn = cells.length;
      final columnSpan = _spanOf(cell, 'colspan');
      cells
        ..add(_cellOf(cell))
        ..addAll(List.filled(columnSpan - 1, ClipboardCell.empty));
      for (var below = 1; below < _spanOf(cell, 'rowspan'); below++) {
        (columnsTakenFromAbove[rowIndex + below] ??= {}).addAll([
          for (var column = 0; column < columnSpan; column++)
            firstColumn + column,
        ]);
      }
    }
    rows.add(cells);
  }
  return rows.isEmpty ? null : rows;
}

Element? _closestTable(Element element) {
  for (
    var ancestor = element.parent;
    ancestor != null;
    ancestor = ancestor.parent
  ) {
    if (ancestor.localName == 'table') return ancestor;
  }
  return null;
}

/// Capped: a mistaken `rowspan="65536"` must not take the memory.
int _spanOf(Element cell, String attribute) =>
    (int.tryParse(cell.attributes[attribute] ?? '') ?? 1).clamp(1, 1000);

ClipboardCell _cellOf(Element cell) =>
    ClipboardCell(_textOf(cell), number: _numberOf(cell));

/// Where Excel writes the number a cell shows.
const _excelNumberAttribute = 'x:num';

/// Where Google Sheets writes the value a cell shows, as JSON: `{"1":3,
/// "3":1234.5}` for a number, the first entry being its kind.
const _sheetsValueAttribute = 'data-sheets-value';
const _sheetsNumberKind = 3;

double? _numberOf(Element cell) {
  final number =
      double.tryParse(cell.attributes[_excelNumberAttribute] ?? '') ??
      _sheetsNumberOf(cell.attributes[_sheetsValueAttribute]);
  return number != null && number.isFinite ? number : null;
}

double? _sheetsNumberOf(String? json) {
  if (json == null) return null;
  try {
    if (jsonDecode(json) case {'1': _sheetsNumberKind, '3': final num number}) {
      return number.toDouble();
    }
  } on FormatException {
    // Not the JSON of Google Sheets: the text of the cell is read instead.
  }
  return null;
}

const _blockElements = {'p', 'div', 'li', 'tr', 'h1', 'h2', 'h3', 'h4'};
const _unreadElements = {'style', 'script', 'head'};
final _htmlWhitespace = RegExp(r'[ \t\r\n]+');

/// The text a browser would show for [cell]: its line breaks are those of
/// `<br>` and of the paragraphs, not those of the HTML source.
String _textOf(Element cell) {
  final lines = [StringBuffer()];
  void read(Node node) {
    if (node is Text) {
      lines.last.write(node.text.replaceAll(_htmlWhitespace, ' '));
      return;
    }
    if (node is! Element || _unreadElements.contains(node.localName)) return;
    if (node.localName == 'br') {
      lines.add(StringBuffer());
      return;
    }
    // A paragraph starts on its own line, and ends it.
    final isBlock = _blockElements.contains(node.localName);
    if (isBlock && lines.last.isNotEmpty) lines.add(StringBuffer());
    node.nodes.forEach(read);
    if (isBlock && lines.last.isNotEmpty) lines.add(StringBuffer());
  }

  cell.nodes.forEach(read);
  return lines.map((line) => line.toString().trim()).join('\n').trim();
}
