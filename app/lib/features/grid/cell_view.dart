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
import 'column_type_ui.dart';
import 'grid_providers.dart';

class CellView extends ConsumerWidget {
  const CellView({
    super.key,
    required this.row,
    required this.column,
    required this.width,
    required this.height,
    required this.selected,
    required this.inSelectedColumnOrRow,
  });

  final SheetRow row;
  final ColumnDef column;
  final double width;
  final double height;
  final bool selected;

  /// In an entirely selected column or row.
  final bool inSelectedColumnOrRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = resolveStyle(
      column,
      row,
      column.type == ColumnType.formula
          ? ref.watch(sheetFormulasProvider(row.sheetId)).column(column.id).unit
          : null,
    );
    // The selected cell of a type entered with the keyboard turns into an input
    // field.
    final editing = selected && typedInCell(column.type);
    final refused = editing && ref.watch(cellEntryProvider) != null;

    // The selected cell of a category or reference column is searched in.
    final choosing = selected && hasCellChoices(column.type);

    final brokenConstraints = ref.watch(
      constraintViolationsProvider(row.sheetId).select(
        (violations) => brokenConstraintsOfCell(violations, row.id, column.id),
      ),
    );

    Widget cellBox(Widget content) =>
        // Sharp one-pixel lines (see Lined). The frame of the selected cell
        // and the chosen borders are drawn on top, like the inner shadow of
        // the mockup, so that the text does not move.
        Lined(
          color: inSelectedColumnOrRow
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
            if (selected) refused ? refusedFrame : selectionFrame,
          ],
          child: _withConstraintMark(
            brokenConstraints,
            Container(
              width: width,
              height: height,
              padding: editing
                  ? _padding.copyWith(
                      right: _padding.right - CellField.caretMargin,
                    )
                  : _padding,
              clipBehavior: Clip.hardEdge,
              decoration: const BoxDecoration(),
              alignment: switch (style.align) {
                TextAlignment.left => Alignment.centerLeft,
                TextAlignment.center => Alignment.center,
                TextAlignment.right => Alignment.centerRight,
              },
              child: content,
            ),
          ),
        );

    return Semantics(
      label: 'Cellule ${column.letter}${row.position + 1}',
      selected: selected,
      child: AppInkWell(
        // A cell is not a button.
        mouseCursor: SystemMouseCursors.basic,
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
                value: _pills(_choiceLabels(ref), style),
                cellBuilder: cellBox,
              )
            : selected
            ? CellKeyboardFocus(
                cell: (row: row, column: column),
                child: cellBox(_content(ref, style)),
              )
            : cellBox(_content(ref, style)),
      ),
    );
  }

  /// The mark lies over the top right corner of [cell], which does not move.
  /// Always a stack: otherwise the cell, and its input field, would be
  /// rebuilt from scratch, losing the focus, when the mark comes or goes.
  static Widget _withConstraintMark(
    BrokenConstraints? brokenConstraints,
    Widget cell,
  ) => Stack(
    children: [
      cell,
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
    final value = row[column.id];
    switch (column.type) {
      case ColumnType.boolean:
        return _boolean(ref, style, value is BoolValue && value.value);

      case ColumnType.percent:
        if (value is NumberValue &&
            style.percentDisplay == PercentDisplay.bar) {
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
                  _number(value, column.type, style),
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
        return _text(_number(value, column.type, style), style);

      case ColumnType.singleCategory:
      case ColumnType.multiCategory:
      case ColumnType.reference:
        return _chips(ref, _choiceLabels(ref), style);

      case ColumnType.formula:
        // An empty row has no computed value.
        final computed = ref.watch(sheetFormulasProvider(row.sheetId));
        final values = computed.column(column.id);
        if (values.hasError) {
          return row.isEmpty
              ? const SizedBox.shrink()
              : _text(formulaErrorMark, style, color: AppColors.danger);
        }
        // A numeric result follows the chosen decimals and symbol, a duration
        // the chosen display, like a Duration column; a date keeps its own
        // presentation.
        final cell = formulaAsCell(values.values[row.id], values.unit);
        if (cell == null) return const SizedBox.shrink();
        if (cell.value case BoolValue(value: final checked)) {
          return _computedBoolean(style, checked);
        }
        return _text(switch (cell.value) {
          NumberValue() => _number(cell.value, cell.type, style),
          DurationValue() => _duration(cell.value, style),
          _ => formatCell(cell.value, cell.type),
        }, style);

      case ColumnType.number:
      case ColumnType.quantity:
        return _text(_number(value, column.type, style), style);

      case ColumnType.text:
        return _text(formatCell(value, column.type), style, opensLinks: true);

      case ColumnType.duration:
        return _text(_duration(value, style), style);

      case ColumnType.date:
      case ColumnType.event:
        return _text(formatCell(value, column.type), style);
    }
  }

  String _duration(CellValue? value, ResolvedStyle style) => formatCell(
    value,
    ColumnType.duration,
    durationDisplay: style.durationDisplay,
  );

  /// The categories of the cell, or the labels of the rows it references.
  List<String> _choiceLabels(WidgetRef ref) {
    final value = row[column.id];
    if (column.type.isCategory) {
      return value is CategoryValue ? value.categories : const [];
    }
    if (value is! ReferenceValue) return const [];
    final target = column.reference?.targetSheetId;
    final labels = target == null
        ? const <RowId, String>{}
        : ref.watch(rowLabelsProvider(target));
    final ids = column.reference?.cardinality == Cardinality.many
        ? value.rowIds
        : value.rowIds.take(1);
    return [for (final id in ids) labels[id] ?? 'Ligne supprimée'];
  }

  /// The pills are followed by the small arrow of the cells with choices, as in
  /// the mockup: it selects the cell and opens its choices.
  Widget _chips(WidgetRef ref, List<String> labels, ResolvedStyle style) => Row(
    children: [
      Expanded(child: _pills(labels, style)),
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
  Widget _pills(List<String> labels, ResolvedStyle style) => style.wrap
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
              children: [for (final label in labels) CategoryChip(label)],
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
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, label) in labels.indexed) ...[
                    if (index > 0) const SizedBox(width: 3),
                    CategoryChip(label),
                  ],
                ],
              ),
            ),
          ),
        );

  /// Like a Boolean cell, but it cannot be changed: a formula computes it.
  Widget _computedBoolean(ResolvedStyle style, bool checked) =>
      switch (style.boolDisplay) {
        BoolDisplay.checkbox => AppCheckbox(value: checked),
        BoolDisplay.toggle => AppSwitch(value: checked),
        BoolDisplay.text => _text(
          checked ? 'Vrai' : 'Faux',
          style,
          color: checked ? AppColors.text : AppColors.textMuted,
        ),
      };

  Widget _boolean(WidgetRef ref, ResolvedStyle style, bool checked) {
    void toggle(bool next) {
      // The keyboard follows, to move on from the cell.
      ref
          .read(selectionProvider.notifier)
          .select(row.id, column.id, edit: true);
      ref.read(pendingSavesProvider.notifier).save(row, {
        column: BoolValue(next),
      });
    }

    switch (style.boolDisplay) {
      case BoolDisplay.checkbox:
        return AppCheckbox(value: checked, onChanged: toggle);
      case BoolDisplay.toggle:
        return AppSwitch(value: checked, onChanged: toggle);
      case BoolDisplay.text:
        return AppInkWell(
          onTap: () => toggle(!checked),
          child: _text(
            checked ? 'Vrai' : 'Faux',
            style,
            color: checked ? AppColors.text : AppColors.textMuted,
          ),
        );
    }
  }
}

/// Also used for referenced rows.
typedef CategoryChip = CategoryPill;
