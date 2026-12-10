import 'package:excellium_core/excellium_core.dart';

/// Presentation only: the stored value does not change. [currency] adds the €
/// symbol, [quantityUnit] the symbol of the unit of a Quantity column.
String formatCell(
  CellValue? value,
  ColumnType type, {
  int? decimals,
  bool currency = false,
  QuantityUnit? quantityUnit,
  DurationDisplay durationDisplay = DurationDisplay.automatic,
  List<Category> categories = const [],
}) => switch (value) {
  null => '',
  TextValue(:final text) => text,
  NumberValue(:final number) => formatAmount(
    number,
    percent: type == ColumnType.percent,
    decimals: decimals,
    currency: currency,
    quantityUnit: type == ColumnType.quantity ? quantityUnit : null,
  ),
  DateValue() || EventValue() => cellInputText(value),
  // Thousands separated like other numbers (`1 590 min`); non-breaking spaces:
  // a duration is never cut at the end of a line.
  DurationValue(:final duration) =>
    durationText(duration, durationDisplay)
        .replaceAllMapped(
          _digits,
          (amount) => formatAmount(double.parse(amount[0]!)),
        )
        .replaceAll(' ', '\u00a0'),
  CategoryValue() => cellInputText(value, categories: categories),
  BoolValue(:final value) => value ? 'Vrai' : 'Faux',
  ReferenceValue(:final rowIds) =>
    rowIds.length == 1 ? '1 référence' : '${rowIds.length} références',
};

final _digits = RegExp(r'\d+');

/// Thousands are separated; without [decimals], there are no trailing zeros.
String formatAmount(
  double number, {
  bool percent = false,
  int? decimals,
  bool currency = false,
  QuantityUnit? quantityUnit,
}) {
  final text = _groupThousands(number, decimals);
  if (percent) return '$text %';
  if (currency) return '$text €';
  if (quantityUnit != null) return '$text ${quantityUnit.symbol}';
  return text;
}

/// "1234567,5" becomes "1 234 567,5".
String _groupThousands(double number, [int? places]) {
  final plain = places == null
      ? formatNumber(number.abs())
      : number.abs().toStringAsFixed(places).replaceAll('.', ',');
  final parts = plain.split(',');
  final digits = parts.first;
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(' ');
    buffer.write(digits[i]);
  }
  final sign = number < 0 ? '-' : '';
  final decimals = parts.length > 1 ? ',${parts[1]}' : '';
  return '$sign$buffer$decimals';
}
