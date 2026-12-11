import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/quantity_unit.dart';
import 'categories.dart';
import 'duration_text.dart';

enum CellInputError {
  notANumber,
  notADate,

  /// Neither a day, nor two days, nor moments written with their time.
  notAnEvent,

  eventEndsBeforeStart,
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
/// such as `1:30`, `1 h 30` or `45 min`, events such as `04/12/2026`,
/// `04/12/2026 – 06/12/2026` or `04/12/2026 9:00 – 11:30` (see
/// [_parseEvent]).
///
/// [quantityUnit] is the unit of a Quantity column: a number alone is in that
/// unit, and `3 km` is converted to it.
///
/// [categories] are those of a Category column, which the input names: one
/// they do not define is a new one (see
/// [CategoryValue.namesOfNewCategories]).
CellInputResult parseCellInput(
  ColumnType type,
  String input, {
  QuantityUnit? quantityUnit,
  List<Category> categories = const [],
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

    case ColumnType.event:
      return _parseEvent(text);

    case ColumnType.duration:
      final duration = parseDuration(text);
      return duration == null
          ? const CellInputRejected(CellInputError.notADuration)
          : CellInputOk(DurationValue(duration));

    case ColumnType.singleCategory:
      return CellInputOk(categoryValueNaming([text], categories));

    case ColumnType.multiCategory:
      return CellInputOk(
        categoryValueNaming(text.split(RegExp('[,;]')), categories),
      );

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

/// Inverse of [parseCellInput]. A reference has no text form. [categories] are
/// those of the column of a Category value, which name what it holds.
String cellInputText(
  CellValue? value, {
  List<Category> categories = const [],
}) => switch (value) {
  null => '',
  TextValue(:final text) => text,
  NumberValue(:final number) => formatNumber(number),
  DateValue(:final date) =>
    '${_two(date.day)}/${_two(date.month)}/${date.year.toString().padLeft(4, '0')}',
  EventValue() => _eventText(value),
  DurationValue(:final duration) => durationText(duration),
  CategoryValue() => categoryNamesAmong({
    for (final category in categories) category.id: category,
  }, value).join(', '),
  BoolValue(:final value) => value ? 'vrai' : 'faux',
  ReferenceValue() => '',
};

/// Separates the two bounds of an event, in its text form.
const String eventBoundsSeparator = ' – ';

/// `04/12/2026`, `04/12/2026 – 06/12/2026`, `04/12/2026 09:00 – 11:30` when it
/// ends on the day it starts, `04/12/2026 22:00 – 05/12/2026 02:00` otherwise.
String _eventText(EventValue event) {
  final firstDay = cellInputText(event.firstDay);
  final endDay = cellInputText(DateValue.fromDateTime(event.end));
  if (!event.hasTime) {
    return event.spansSeveralDays
        ? '$firstDay$eventBoundsSeparator$endDay'
        : firstDay;
  }
  final start = '$firstDay ${eventTimeText(event.start)}';
  if (event.end == event.start) return start;
  final endsOnItsFirstDay = endDay == firstDay;
  return '$start$eventBoundsSeparator'
      '${endsOnItsFirstDay ? '' : '$endDay '}${eventTimeText(event.end)}';
}

/// `09:05`
String eventTimeText(DateTime moment) =>
    '${_two(moment.hour)}:${_two(moment.minute)}';

/// French convention: decimal comma, without trailing zeros.
String formatNumber(double number) {
  if (number == number.roundToDouble() && number.abs() < 1e15) {
    return number.toInt().toString();
  }
  return _withoutExponent(number.toString()).replaceAll('.', ',');
}

/// The shortest form of a double, without the exponent that Dart writes below
/// 1e-6 and from 1e21, which the input would not read back: "1.5e-7" becomes
/// "0.00000015". A whole number loses its ".0".
String _withoutExponent(String shortest) {
  final match = RegExp(r'^(-?)(\d+)(?:\.(\d+))?e([+-]\d+)$')
      .firstMatch(shortest);
  if (match == null) {
    return shortest.endsWith('.0')
        ? shortest.substring(0, shortest.length - 2)
        : shortest;
  }
  final sign = match[1]!;
  final digits = '${match[2]}${match[3] ?? ''}';
  final pointAfter = match[2]!.length + int.parse(match[4]!);
  if (pointAfter <= 0) return '${sign}0.${'0' * -pointAfter}$digits';
  if (pointAfter >= digits.length) {
    return '$sign$digits${'0' * (pointAfter - digits.length)}';
  }
  return '$sign${digits.substring(0, pointAfter)}.'
      '${digits.substring(pointAfter)}';
}

/// Returns `null` if the value makes no sense in the new type.
///
/// [sourceUnit] is the unit of the column when it is a Quantity column: its
/// numbers become a text such as `3 km`. [targetUnit] is the one it has once
/// it is a Quantity column (see [unitOnBecomingQuantity]).
///
/// [sourceCategories] are those of the column [value] comes from, and
/// [targetCategories] those of the column it goes to: the same ones, unless
/// given, as for a column that changes type. Between two columns, a category
/// goes by its name.
CellValue? convertCellValue(
  CellValue? value,
  ColumnType target, {
  QuantityUnit? sourceUnit,
  QuantityUnit? targetUnit,
  List<Category> sourceCategories = const [],
  List<Category>? targetCategories,
}) {
  if (value == null) return null;
  var source = value;
  if (value is CategoryValue) {
    final staysInItsColumn = targetCategories == null;
    if (staysInItsColumn && value.fits(target)) return value;
    if (target == ColumnType.singleCategory) {
      // The one the cell shows first.
      final first = sourceCategories.firstWhereOrNull(
        (category) => value.categoryIds.contains(category.id),
      );
      if (first == null) return null;
      source = CategoryValue.single(first.id);
      if (staysInItsColumn) return source;
    }
  } else if (value.fits(target)) {
    return value;
  }
  if (value is EventValue && target == ColumnType.date) return value.firstDay;
  final text = switch ((source, sourceUnit)) {
    (NumberValue(:final number), final unit?) =>
      '${formatNumber(number)} ${unit.symbol}',
    _ => cellInputText(source, categories: sourceCategories),
  };
  final result = parseCellInput(
    target,
    text,
    quantityUnit: targetUnit,
    categories: targetCategories ?? sourceCategories,
  );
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
    if (_splitQuantity(cellInputText(value, categories: column.categories))
        case (:final symbol, number: _) when symbol.isNotEmpty) {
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

/// One bound, or two separated by a dash with spaces around it, an en or em
/// dash, an arrow or "au", after an optional "du". A bound is a date,
/// optionally followed by a time (`9:00`, `9h`, `9 h 30`, after "à" if
/// wanted); the second bound may be a time alone, on the day of the first.
/// Both bounds have a time, or neither. A single moment is an event that ends
/// when it starts.
CellInputResult _parseEvent(String text) {
  final iso = EventValue.tryParseIso(text);
  if (iso != null) return CellInputOk(iso);
  final isoBounds = text.split('/');
  final readsWithSwappedIsoBounds =
      isoBounds.length == 2 &&
      EventValue.tryParseIso('${isoBounds[1]}/${isoBounds[0]}') != null;
  if (readsWithSwappedIsoBounds) {
    return const CellInputRejected(CellInputError.eventEndsBeforeStart);
  }

  final bounds = text
      .replaceFirst(RegExp(r'^du\s+', caseSensitive: false), '')
      .split(RegExp(r'\s*[–—→]\s*|\s+-\s+|\s+au\s+', caseSensitive: false));
  final start = bounds.length > 2 ? null : _parseEventBound(bounds.first);
  final startDay = start?.day;
  if (start == null || startDay == null) {
    return const CellInputRejected(CellInputError.notAnEvent);
  }
  final startTime = start.time;
  if (bounds.length == 1) {
    return CellInputOk(
      startTime == null
          ? EventValue.allDay(startDay, startDay)
          : EventValue.timed(
              startDay.date.add(startTime),
              startDay.date.add(startTime),
            ),
    );
  }

  final end = _parseEventBound(bounds.last);
  if (end == null || (startTime == null) != (end.time == null)) {
    return const CellInputRejected(CellInputError.notAnEvent);
  }
  final endDay = end.day ?? startDay;
  if (startTime == null) {
    if (endDay.date.isBefore(startDay.date)) {
      return const CellInputRejected(CellInputError.eventEndsBeforeStart);
    }
    return CellInputOk(EventValue.allDay(startDay, endDay));
  }
  final startMoment = startDay.date.add(startTime);
  final endMoment = endDay.date.add(end.time!);
  if (endMoment.isBefore(startMoment)) {
    return const CellInputRejected(CellInputError.eventEndsBeforeStart);
  }
  return CellInputOk(EventValue.timed(startMoment, endMoment));
}

/// [day] is `null` for a time alone, [time] for a day alone.
typedef _EventBound = ({DateValue? day, Duration? time});

_EventBound? _parseEventBound(String input) {
  final text = input.trim();
  final time = _parseTimeOfDay(text);
  if (time != null) return (day: null, time: time);
  final match = RegExp(
    r'^(\S+)(?:\s+(?:à\s+)?(.+))?$',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) return null;
  final day = _parseDate(match.group(1)!);
  if (day == null) return null;
  if (match.group(2) == null) return (day: day, time: null);
  final timeAfterDay = _parseTimeOfDay(match.group(2)!);
  return timeAfterDay == null ? null : (day: day, time: timeAfterDay);
}

/// `9:00`, `09:30`, `9h`, `9 h 30`; from 0:00 to 23:59.
Duration? _parseTimeOfDay(String input) {
  final match = RegExp(
    r'^(\d{1,2})\s*(?::|h)\s*(\d{2})?$',
    caseSensitive: false,
  ).firstMatch(input.trim());
  if (match == null) return null;
  final usesColon = input.contains(':');
  if (usesColon && match.group(2) == null) return null;
  final hours = int.parse(match.group(1)!);
  final minutes = int.parse(match.group(2) ?? '0');
  if (hours > 23 || minutes > 59) return null;
  return Duration(hours: hours, minutes: minutes);
}

bool? _parseBool(String input) => switch (input.toLowerCase()) {
  'vrai' || 'oui' || 'true' || '1' || 'x' => true,
  'faux' || 'non' || 'false' || '0' => false,
  _ => null,
};
