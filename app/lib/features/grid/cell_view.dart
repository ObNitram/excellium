import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/linked_text.dart';
import '../../shared/pixel_lines.dart';
import '../constraints/constraint_mark.dart';
import '../editing/cell_choices.dart';
import '../editing/cell_entry.dart';
import '../formulas/formula_text.dart';
import 'cell_field.dart';
import 'cell_format.dart';
import 'cell_keys.dart';
import 'cell_range.dart';
import 'column_type_ui.dart';
import 'grid_providers.dart';

/// What the cells of a sheet show besides their row and their column.
///
/// The grid watches it once for all its cells: a watch in each cell of every
/// row that scrolls into view, then its removal, made fast scrolling stutter.
final class CellSources {
  CellSources.watch(WidgetRef ref, SheetId sheetId, List<ColumnDef> columns)
    : constraintViolations = ref.watch(constraintViolationsProvider(sheetId)),
      formulas = columns.any((column) => column.type == ColumnType.formula)
          ? ref.watch(sheetFormulasProvider(sheetId))
          : null,
      displayedTypes = {
        for (final column in columns)
          column.id: watchedDisplayedColumnType(ref, column),
      },
      referencedRowLabels = {
        for (final column in columns)
          if (column.reference?.targetSheetId case final target?
              when column.type == ColumnType.reference)
            column.id: ref.watch(rowLabelsProvider(target)),
      },
      referencedRowPositions = {
        for (final column in columns)
          if (column.reference?.targetSheetId case final target?
              when column.type == ColumnType.reference)
            column.id: ref.watch(rowPositionsProvider(target)),
      };

  final SheetConstraintViolations constraintViolations;

  /// Only watched when one of the columns is a Formula column.
  final SheetFormulas? formulas;

  final Map<ColumnId, ColumnType> displayedTypes;

  /// For each Reference column, the labels of the rows it can point to.
  final Map<ColumnId, Map<RowId, String>> referencedRowLabels;

  final Map<ColumnId, Map<RowId, int>> referencedRowPositions;
}

/// Where another participant of a shared workbook stands. Their name sticks
/// out above the cell, unless [nameAbove] is false: the first row has the
/// column headers above it, which would hide it.
typedef RemoteCursor = ({Color color, String name, bool nameAbove});

/// The name of another participant, on the top right corner of the cell they
/// stand on, in their color, as in a shared spreadsheet.
class RemoteCursorName extends StatelessWidget {
  const RemoteCursorName({
    super.key,
    required this.color,
    required this.name,
    required this.above,
  });

  final Color color;
  final String name;
  final bool above;

  static const double height = 14;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    constraints: const BoxConstraints(maxWidth: 120),
    padding: const EdgeInsets.symmetric(horizontal: 4),
    decoration: BoxDecoration(
      color: color,
      borderRadius: above
          ? const BorderRadius.vertical(top: Radius.circular(3))
          : const BorderRadius.only(bottomLeft: Radius.circular(3)),
    ),
    child: Text(
      name,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontFamily: AppFonts.sans,
        fontSize: 10,
        height: height / 10,
        fontWeight: FontWeight.w600,
        color: AppColors.surface,
      ),
    ),
  );
}

class CellView extends ConsumerWidget {
  const CellView({
    super.key,
    required this.row,
    required this.column,
    required this.width,
    required this.height,
    required this.selected,
    required this.inSelectedColumnOrRow,
    this.inSelectedRange = false,
    this.activeInRange = false,
    this.rangeLines,
    this.fillPreviewLines,
    this.remoteSelectionLines = const [],
    this.remoteCursor,
    required this.sources,
  });

  final SheetRow row;
  final ColumnDef column;
  final double width;
  final double height;
  final bool selected;

  /// In an entirely selected column or row.
  final bool inSelectedColumnOrRow;

  final bool inSelectedRange;

  /// The cell the range was started from, which Enter, Tab and the arrows
  /// move from: framed like a selected cell, inside the range.
  final bool activeInRange;

  /// The parts of the thin line around a selected range that lie on the grid
  /// lines of this cell, as in a spreadsheet. A cell just above the range, or
  /// on its left, draws some too.
  final Edges? rangeLines;

  /// Likewise, around what the fill handle being dragged is about to fill.
  final Edges? fillPreviewLines;

  /// The parts of the lines around the selections of the other participants
  /// of a shared workbook that lie on the grid lines of this cell, each in the
  /// color of its participant.
  final List<Edges> remoteSelectionLines;

  /// Set when another participant of a shared workbook stands on this cell.
  final RemoteCursor? remoteCursor;

  final CellSources sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = resolveStyle(
      column,
      row,
      sources.displayedTypes[column.id] ?? column.type,
    );
    // The selected cell of a type entered with the keyboard turns into an input
    // field.
    final editing = selected && typedInCell(column.type);
    final refused = editing && ref.watch(cellEntryProvider) != null;

    // The selected cell of a category or reference column is searched in.
    final choosing = selected && hasCellChoices(column.type);

    final brokenConstraints = brokenConstraintsOfCell(
      sources.constraintViolations,
      row.id,
      column.id,
    );

    Widget cellBox(Widget content) =>
        // Sharp one-pixel lines (see Lined). The frame of the selected cell
        // and the chosen borders are drawn on top, like the inner shadow of
        // the mockup, so that the text does not move.
        Lined(
          color: inSelectedColumnOrRow || inSelectedRange
              ? AppColors.columnTint
              : (style.fillColor == null
                    ? AppColors.surface
                    : Color(style.fillColor!)),
          edges: [
            gridCellEdges,
            ?switch (style.border) {
              CellBorder.none => null,
              CellBorder.bottom => const Edges(bottom: Line(AppColors.text)),
              CellBorder.box => const Edges.all(Line(AppColors.text)),
            },
            ...remoteSelectionLines,
            if (remoteCursor case (:final color, name: _, nameAbove: _))
              Edges.all(Line(color, 2)),
            ?fillPreviewLines,
            ?rangeLines,
            if (selected) refused ? refusedFrame : selectionFrame,
            if (activeInRange) selectionFrame,
          ],
          child: _withCornerMarks(
            brokenConstraints,
            remoteCursor,
            SizedBox(
              width: width,
              height: height,
              child: ClipRect(
                child: Padding(
                  padding: editing
                      ? _padding.copyWith(
                          right: _padding.right - CellField.caretMargin,
                        )
                      : _padding,
                  child: Align(
                    alignment: switch (style.align) {
                      TextAlignment.left => Alignment.centerLeft,
                      TextAlignment.center => Alignment.center,
                      TextAlignment.right => Alignment.centerRight,
                    },
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        );

    return CellRangeTarget(
      cell: (rowId: row.id, columnId: column.id),
      child: Semantics(
        label: 'Cellule ${column.letter}${row.position + 1}',
        selected: selected || inSelectedRange,
        // A cell is not a button: a plain gesture detector rather than an ink
        // well, which costs much more in every cell of the rows that scroll
        // into view, and whose hover the background of the cell would hide.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // A click selects the cell and opens the input: the user types right
          // away, in the cell.
          onTap: () => ref
              .read(selectionProvider.notifier)
              .select(row.id, column.id, edit: true),
          child: editing
              ? cellBox(
                  CellField(
                    cell: (row: row, column: column),
                    style: _textStyle(style),
                    textAlign: _textAlign(style),
                    wrap: style.wrap,
                  ),
                )
              : choosing
              ? CellChoiceField(
                  cell: (row: row, column: column),
                  textStyle: _textStyle(style),
                  value: _pills(_choicePills(), style),
                  cellBuilder: cellBox,
                )
              : selected
              ? CellKeyboardFocus(
                  cell: (row: row, column: column),
                  child: cellBox(_content(ref, style)),
                )
              : cellBox(_content(ref, style)),
        ),
      ),
    );
  }

  /// The marks lie over the corners of [cell], which does not move. Always a
  /// stack: otherwise the cell, and its input field, would be rebuilt from
  /// scratch, losing the focus, when a mark comes or goes.
  static Widget _withCornerMarks(
    BrokenConstraints? brokenConstraints,
    RemoteCursor? remoteCursor,
    Widget cell,
  ) => Stack(
    // The name of a participant standing on the cell sticks out above it.
    clipBehavior: Clip.none,
    children: [
      cell,
      if (remoteCursor case (:final color, :final name, :final nameAbove))
        Positioned(
          top: nameAbove ? -RemoteCursorName.height : 0,
          // On the right, where the text of the cell above, mostly on the
          // left, is less often.
          right: 0,
          child: RemoteCursorName(color: color, name: name, above: nameAbove),
        ),
      if (brokenConstraints case (:final severity, :final text))
        Positioned(
          top: 0,
          right: 0,
          child: Tooltip(
            message: text,
            child: ConstraintMark(severity: severity),
          ),
        ),
    ],
  );

  static TextAlign _textAlign(ResolvedStyle style) => switch (style.align) {
    TextAlignment.left => TextAlign.left,
    TextAlignment.center => TextAlign.center,
    TextAlignment.right => TextAlign.right,
  };

  /// 7 px of padding; 4 px on the left of the pills, and 1 px on the right of
  /// the button of their arrow, which has 4 px around it.
  EdgeInsets get _padding => hasCellChoices(column.type)
      ? const EdgeInsets.only(left: 4, right: 1)
      : const EdgeInsets.symmetric(horizontal: 7);

  TextStyle _textStyle(ResolvedStyle style, {Color color = AppColors.text}) =>
      TextStyle(
        fontFamily: switch (style.font) {
          CellFont.sans => AppFonts.sans,
          CellFont.serif => AppFonts.serif,
          CellFont.mono => AppFonts.mono,
        },
        fontSize: AppFonts.pixels(style.fontSize),
        // The chosen color takes precedence over the one required by the value
        // (Faux in gray), except for errors, which stay red.
        color: style.textColor != null && color != AppColors.danger
            ? Color(style.textColor!)
            : color,
        fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
        fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
        decoration: style.underline ? TextDecoration.underline : null,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// With [opensLinks], the web addresses, email addresses and phone numbers
  /// of [text] are links.
  Widget _text(
    String text,
    ResolvedStyle style, {
    Color color = AppColors.text,
    bool opensLinks = false,
  }) {
    // With wrapping, the text takes the whole height of the row; what exceeds
    // it is clipped.
    final maxLines = style.wrap ? null : 1;
    final overflow = style.wrap ? TextOverflow.clip : TextOverflow.ellipsis;
    if (opensLinks) {
      return LinkedText(
        text,
        maxLines: maxLines,
        softWrap: style.wrap,
        overflow: overflow,
        textAlign: _textAlign(style),
        style: _textStyle(style, color: color),
      );
    }
    return Text(
      text,
      maxLines: maxLines,
      softWrap: style.wrap,
      overflow: overflow,
      textAlign: _textAlign(style),
      style: _textStyle(style, color: color),
    );
  }

  String _number(CellValue? value, ColumnType type, ResolvedStyle style) =>
      formatCell(
        value,
        type,
        decimals: style.decimals,
        currency:
            type == ColumnType.number &&
            style.numberFormat == NumberDisplay.currency,
        quantityUnit: column.quantityUnit,
      );

  Widget _content(WidgetRef ref, ResolvedStyle style) {
    switch (column.type) {
      case ColumnType.singleCategory:
      case ColumnType.multiCategory:
      case ColumnType.reference:
        return _chips(ref, _choicePills(), style);

      case ColumnType.formula:
        // Watched by the grid, which shows this Formula column.
        final formulas = sources.formulas!;
        if (formulas.column(column.id).hasError) {
          // An empty row has no computed value.
          return row.isEmpty
              ? const SizedBox.shrink()
              : _text(formulaErrorMark, style, color: AppColors.danger);
        }
        final computed = computedCell(formulas, column, row);
        if (computed == null) return const SizedBox.shrink();
        return _value(
          ref,
          style,
          computed.value,
          computed.type,
          changeable: false,
        );

      case ColumnType.text:
      case ColumnType.number:
      case ColumnType.percent:
      case ColumnType.quantity:
      case ColumnType.boolean:
      case ColumnType.date:
      case ColumnType.event:
      case ColumnType.duration:
        return _value(
          ref,
          style,
          row[column.id],
          column.type,
          changeable: true,
        );
    }
  }

  /// [value] as a column of [type] shows it, whether it was entered or is the
  /// result of a formula. Only an entered value is [changeable] in the cell.
  Widget _value(
    WidgetRef ref,
    ResolvedStyle style,
    CellValue? value,
    ColumnType type, {
    required bool changeable,
  }) => switch (type) {
    ColumnType.boolean => _boolean(
      ref,
      style,
      value is BoolValue && value.value,
      changeable: changeable,
    ),
    ColumnType.percent
        when value is NumberValue &&
            style.percentDisplay == PercentDisplay.bar =>
      _percentBar(value, style),
    ColumnType.number ||
    ColumnType.percent ||
    ColumnType.quantity => _text(_number(value, type, style), style),
    ColumnType.text => _text(formatCell(value, type), style, opensLinks: true),
    ColumnType.duration => _text(_duration(value, style), style),
    _ => _text(formatCell(value, type), style),
  };

  /// [value] in points: 100 fills the bar.
  Widget _percentBar(NumberValue value, ResolvedStyle style) {
    final ratio = (value.number / 100).clamp(0, 1).toDouble();
    return Row(
      children: [
        Expanded(
          child: Container(
            key: const Key('percent-bar'),
            height: 8,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: AppColors.headerLine,
              borderRadius: BorderRadius.circular(4),
            ),
            child: FractionallySizedBox(
              widthFactor: ratio,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Text(
            _number(value, ColumnType.percent, style),
            textAlign: TextAlign.right,
            style: _textStyle(
              style,
              color: AppColors.textSubtle,
            ).copyWith(fontSize: 11),
          ),
        ),
      ],
    );
  }

  String _duration(CellValue? value, ResolvedStyle style) => formatCell(
    value,
    ColumnType.duration,
    durationDisplay: style.durationDisplay,
  );

  /// The categories of the cell, or the rows it references, with the colors
  /// their column gives them.
  List<_Pill> _choicePills() {
    final value = row[column.id];
    if (column.type.isCategory) {
      return [
        for (final category in column.categoriesOf(value))
          (label: category.name, color: column.pillColors[category.id]),
        // Shown while they are saved: their column defines them then.
        if (value is CategoryValue)
          for (final name in value.namesOfNewCategories)
            (label: name, color: null),
      ];
    }
    if (value is! ReferenceValue) return const [];
    final labels =
        sources.referencedRowLabels[column.id] ?? const <RowId, String>{};
    final inSheetOrder = rowIdsInSheetOrder(
      value.rowIds,
      sources.referencedRowPositions[column.id] ?? const {},
    );
    final ids = column.reference?.cardinality == Cardinality.many
        ? inSheetOrder
        : inSheetOrder.take(1);
    return [
      for (final id in ids)
        (
          label: labels[id] ?? 'Ligne supprimée',
          color: column.pillColors[id.value],
        ),
    ];
  }

  /// The pills are followed by the small arrow of the cells with choices, as in
  /// the mockup: it selects the cell and opens its choices.
  Widget _chips(WidgetRef ref, List<_Pill> pills, ResolvedStyle style) => Row(
    children: [
      Expanded(child: _pills(pills, style)),
      CellChoicesArrow(
        open: false,
        onTap: () {
          ref
              .read(cellChoicesToOpenProvider.notifier)
              .request(row.id, column.id);
          ref
              .read(selectionProvider.notifier)
              .select(row.id, column.id, edit: true);
        },
      ),
    ],
  );

  /// Those that exceed the width of the cell are clipped, without any layout
  /// error. With wrapping, pills wrap; what exceeds the height of the row is
  /// clipped.
  Widget _pills(List<_Pill> pills, ResolvedStyle style) => style.wrap
      ? ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 3,
              runSpacing: 3,
              alignment: switch (style.align) {
                TextAlignment.left => WrapAlignment.start,
                TextAlignment.center => WrapAlignment.center,
                TextAlignment.right => WrapAlignment.end,
              },
              children: [
                for (final pill in pills)
                  CategoryChip(pill.label, color: pill.color),
              ],
            ),
          ),
        )
      : ClipRect(
          child: Align(
            alignment: switch (style.align) {
              TextAlignment.left => Alignment.centerLeft,
              TextAlignment.center => Alignment.center,
              TextAlignment.right => Alignment.centerRight,
            },
            // Pills wider than the cell start at its left edge, and what
            // exceeds it is clipped.
            child: UnconstrainedBox(
              constrainedAxis: Axis.vertical,
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.hardEdge,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, pill) in pills.indexed) ...[
                    if (index > 0) const SizedBox(width: 3),
                    CategoryChip(pill.label, color: pill.color),
                  ],
                ],
              ),
            ),
          ),
        );

  /// The result of a formula, not [changeable], cannot be checked by hand.
  Widget _boolean(
    WidgetRef ref,
    ResolvedStyle style,
    bool checked, {
    required bool changeable,
  }) {
    void toggle(bool next) {
      // The keyboard follows, to move on from the cell.
      ref
          .read(selectionProvider.notifier)
          .select(row.id, column.id, edit: true);
      ref.read(pendingSavesProvider.notifier).save(row, {
        column: BoolValue(next),
      });
    }

    final text = _text(
      checked ? 'Vrai' : 'Faux',
      style,
      color: checked ? AppColors.text : AppColors.textMuted,
    );
    switch (style.boolDisplay) {
      case BoolDisplay.checkbox:
        return AppCheckbox(
          value: checked,
          onChanged: changeable ? toggle : null,
        );
      case BoolDisplay.toggle:
        return AppSwitch(value: checked, onChanged: changeable ? toggle : null);
      case BoolDisplay.text:
        return changeable
            ? AppInkWell(onTap: () => toggle(!checked), child: text)
            : text;
    }
  }
}

/// Also used for referenced rows.
typedef CategoryChip = CategoryPill;

/// `null` [color] for the default tint.
typedef _Pill = ({String label, int? color});
