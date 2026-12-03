import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/quantity_unit.dart';

enum CellInputError {
  notANumber,
  notADate,
  notADuration,
  notABoolean,

  /// Neither a number nor a number followed by a known unit.
  notAQuantity,

  /// A known unit, but one that measures something else than the unit of the
  /// column: kilograms in a column of meters.
  unitOfAnotherDimension,

  /// A unit of the same dimension that does not convert to the one of the
  /// column: bags in a column of pieces.
  unconvertibleUnit,

  /// A unit was typed, but the column has none yet to convert it to.
  quantityUnitNotChosen,

  /// The type is not entered with the keyboard (a reference is picked).
  notTypable,
}

sealed class CellInputResult {
  const CellInputResult();
}

/// [value] is `null` when the input empties the cell.
final class CellInputOk extends CellInputResult {
  const CellInputOk(this.value);

  final CellValue? value;
}

final class CellInputRejected extends CellInputResult {
  const CellInputRejected(this.error);

  final CellInputError error;
}

/// Follows French conventions: decimal comma, `DD/MM/YYYY` dates, durations
/// such as `1:30`, `1 h 30` or `45 min`.
///
/// [quantityUnit] is the unit of a Quantity column: a number alone is in that
/// unit, and `3 km` is converted to it.
CellInputResult parseCellInput(
  ColumnType type,
  String input, {
  QuantityUnit? quantityUnit,
}) {
  final text = input.trim();
  if (text.isEmpty) return const CellInputOk(null);

  switch (type) {
    case ColumnType.text:
      return CellInputOk(TextValue(text));

    case ColumnType.quantity:
      return _parseQuantity(text, quantityUnit);

    case ColumnType.number:
    case ColumnType.percent:
      final number = _parseNumber(
        type == ColumnType.percent ? text.replaceAll('%', '') : text,
      );
      return number == null
          ? const CellInputRejected(CellInputError.notANumber)
          : CellInputOk(NumberValue(number));

    case ColumnType.date:
      final date = _parseDate(text);
      return date == null
          ? const CellInputRejected(CellInputError.notADate)
          : CellInputOk(date);

    case ColumnType.duration:
      final duration = _parseDuration(text);
      return duration == null
          ? const CellInputRejected(CellInputError.notADuration)
          : CellInputOk(DurationValue(duration));

    case ColumnType.singleCategory:
      return CellInputOk(CategoryValue.single(text));

    case ColumnType.multiCategory:
      final seen = <String>{};
      final categories = [
        for (final part in text.split(RegExp('[,;]')))
          if (part.trim().isNotEmpty && seen.add(part.trim())) part.trim(),
      ];
      return CellInputOk(categories.isEmpty ? null : CategoryValue(categories));

    case ColumnType.boolean:
      final value = _parseBool(text);
      return value == null
          ? const CellInputRejected(CellInputError.notABoolean)
          : CellInputOk(BoolValue(value));

    case ColumnType.reference:
    case ColumnType.formula:
      return const CellInputRejected(CellInputError.notTypable);
  }
}

/// Inverse of [parseCellInput]. A reference has no text form.
String cellInputText(CellValue? value) => switch (value) {
  null => '',
  TextValue(:final text) => text,
  NumberValue(:final number) => formatNumber(number),
  DateValue(:final date) =>
    '${_two(date.day)}/${_two(date.month)}/${date.year.toString().padLeft(4, '0')}',
  DurationValue(:final duration) =>
    '${duration.inHours}:${_two(duration.inMinutes.remainder(60))}',
  CategoryValue(:final categories) => categories.join(', '),
  BoolValue(:final value) => value ? 'vrai' : 'faux',
  ReferenceValue() => '',
};

/// French convention: decimal comma, without trailing zeros.
String formatNumber(double number) {
  if (number == number.roundToDouble() && number.abs() < 1e15) {
    return number.toInt().toString();
  }
  return number.toString().replaceAll('.', ',');
}

/// Returns `null` if the value makes no sense in the new type.
///
/// [sourceUnit] is the unit of the column when it is a Quantity column: its
/// numbers become a text such as `3 km`. [targetUnit] is the one it has once
/// it is a Quantity column (see [unitOnBecomingQuantity]).
CellValue? convertCellValue(
  CellValue? value,
  ColumnType target, {
  QuantityUnit? sourceUnit,
  QuantityUnit? targetUnit,
}) {
  if (value == null) return null;
  if (value.fits(target)) return value;
  if (value is CategoryValue && target == ColumnType.singleCategory) {
    return CategoryValue.single(value.categories.first);
  }
  final text = switch ((value, sourceUnit)) {
    (NumberValue(:final number), final unit?) =>
      '${formatNumber(number)} ${unit.symbol}',
    _ => cellInputText(value),
  };
  final result = parseCellInput(target, text, quantityUnit: targetUnit);
  return switch (result) {
    CellInputOk(:final value) => value,
    CellInputRejected() => null,
  };
}

/// The unit a column takes when it becomes a Quantity column: that of the
/// first of its [values] written with a unit (`3 km`), so that they convert;
/// otherwise the one it had the last time it was a Quantity column.
QuantityUnit? unitOnBecomingQuantity(
  ColumnDef column,
  Iterable<CellValue?> values,
) {
  for (final value in values) {
    if (value == null || value is NumberValue) continue;
    if (_splitQuantity(cellInputText(value)) case (:final symbol, number: _)
        when symbol.isNotEmpty) {
      if (quantityUnitWithSymbol(symbol) case final unit?) return unit;
    }
  }
  return column.quantityUnit;
}

CellInputResult _parseQuantity(String text, QuantityUnit? columnUnit) {
  final parts = _splitQuantity(text);
  final number = parts == null ? null : _parseNumber(parts.number);
  if (parts == null || number == null) {
    return const CellInputRejected(CellInputError.notAQuantity);
  }
  if (parts.symbol.isEmpty) return CellInputOk(NumberValue(number));
  final unit = quantityUnitWithSymbol(
    parts.symbol,
    within: columnUnit?.dimension,
  );
  if (unit == null) return const CellInputRejected(CellInputError.notAQuantity);
  if (columnUnit == null) {
    return const CellInputRejected(CellInputError.quantityUnitNotChosen);
  }
  if (unit.dimension != columnUnit.dimension) {
    return const CellInputRejected(CellInputError.unitOfAnotherDimension);
  }
  if (!unit.convertsTo(columnUnit)) {
    return const CellInputRejected(CellInputError.unconvertibleUnit);
  }
  return CellInputOk(NumberValue(unit.convert(number, columnUnit)));
}

/// `1 200,5 km` gives `1 200,5` and `km`; `null` when the text does not start
/// with a number.
({String number, String symbol})? _splitQuantity(String text) {
  final match = RegExp(r'^([+-]?[\d\s\u00a0\u202f]*[.,]?\d*)\s*(.*)$')
      .firstMatch(text.trim());
  final number = match?.group(1)?.trim() ?? '';
  if (!number.contains(RegExp(r'\d'))) return null;
  return (number: number, symbol: match!.group(2)!.trim());
}

String _two(int n) => n.toString().padLeft(2, '0');

double? _parseNumber(String input) {
  final cleaned = input.replaceAll(RegExp(r'[\s  ]'), '').replaceAll(',', '.');
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$').hasMatch(cleaned)) return null;
  final value = double.tryParse(cleaned);
  return (value == null || !value.isFinite) ? null : value;
}

DateValue? _parseDate(String input) {
  final iso = DateValue.tryParseIso(input);
  if (iso != null) return iso;
  final match = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$')
      .firstMatch(input);
  if (match == null) return null;
  final day = match.group(1)!.padLeft(2, '0');
  final month = match.group(2)!.padLeft(2, '0');
  return DateValue.tryParseIso('${match.group(3)}-$month-$day');
}

Duration? _parseDuration(String input) {
  final text = input.toLowerCase().replaceAll(RegExp(r'[\s  ]'), '');

  final hoursColonMinutes = RegExp(r'^(\d+):(\d{1,2})$').firstMatch(text);
  if (hoursColonMinutes != null) {
    final minutes = int.parse(hoursColonMinutes.group(2)!);
    if (minutes > 59) return null;
    return Duration(
      hours: int.parse(hoursColonMinutes.group(1)!),
      minutes: minutes,
    );
  }

  final hoursWithOptionalMinutes = RegExp(r'^(\d+)h(\d{1,2})?(?:min|m)?$')
      .firstMatch(text);
  if (hoursWithOptionalMinutes != null) {
    final minutes = int.parse(hoursWithOptionalMinutes.group(2) ?? '0');
    if (minutes > 59) return null;
    return Duration(
      hours: int.parse(hoursWithOptionalMinutes.group(1)!),
      minutes: minutes,
    );
  }

  final minutesOnly = RegExp(r'^(\d+)(?:min|m)$').firstMatch(text);
  if (minutesOnly != null) {
    return Duration(minutes: int.parse(minutesOnly.group(1)!));
  }

  return null;
}

bool? _parseBool(String input) => switch (input.toLowerCase()) {
  'vrai' || 'oui' || 'true' || '1' || 'x' => true,
  'faux' || 'non' || 'false' || '0' => false,
  _ => null,
};
