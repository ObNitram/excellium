import '../model/column.dart';
import '../model/row.dart';
import '../model/style.dart';
import '../ports/formula.dart';

typedef ResolvedStyle = ({
  bool bold,
  bool italic,
  bool underline,
  TextAlignment align,
  BoolDisplay boolDisplay,
  PercentDisplay percentDisplay,
  DurationDisplay durationDisplay,
  CellFont font,

  /// In points.
  int fontSize,

  /// In ARGB; `null` means the color of the interface.
  int? textColor,
  int? fillColor,
  CellBorder border,
  bool wrap,
  NumberDisplay numberFormat,

  /// `null` means as many decimals as needed, without trailing zeros.
  int? decimals,
});

/// A Formula column that gives checkboxes ([formulaUnit]) centers them, like
/// a Boolean column.
TextAlignment defaultAlignment(ColumnType type, {FormulaUnit? formulaUnit}) =>
    switch (type) {
      ColumnType.formula when formulaUnit == FormulaUnit.boolean =>
        TextAlignment.center,
      ColumnType.number ||
      ColumnType.percent ||
      ColumnType.quantity ||
      ColumnType.date ||
      ColumnType.duration ||
      ColumnType.formula => TextAlignment.right,
      ColumnType.boolean => TextAlignment.center,
      _ => TextAlignment.left,
    };

/// The cell style takes precedence. Without [row], returns the style of the
/// column alone. [formulaUnit] is the unit of the results of a Formula column.
ResolvedStyle resolveStyle(
  ColumnDef column, [
  SheetRow? row,
  FormulaUnit? formulaUnit,
]) {
  final style = column.style.merge(row?.styles[column.id]);
  return (
    bold: style.bold ?? false,
    italic: style.italic ?? false,
    underline: style.underline ?? false,
    align:
        style.align ?? defaultAlignment(column.type, formulaUnit: formulaUnit),
    boolDisplay: style.boolDisplay ?? BoolDisplay.checkbox,
    percentDisplay: style.percentDisplay ?? PercentDisplay.value,
    durationDisplay: style.durationDisplay ?? DurationDisplay.automatic,
    font: style.font ?? CellFont.sans,
    fontSize: style.fontSize ?? CellStyle.defaultFontSize,
    // 0 means explicitly set back to the default.
    textColor: style.textColor == 0 ? null : style.textColor,
    fillColor: style.fillColor == 0 ? null : style.fillColor,
    border: style.border ?? CellBorder.none,
    wrap: style.wrap ?? false,
    numberFormat: style.numberFormat ?? NumberDisplay.automatic,
    // -1 means explicitly set back to automatic.
    decimals: (style.decimals ?? -1) < 0 ? null : style.decimals,
  );
}
