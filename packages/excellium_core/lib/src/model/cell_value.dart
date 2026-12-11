import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'column.dart';
import 'ids.dart';

/// An empty cell has no value (`null`).
@immutable
sealed class CellValue {
  const CellValue();

  bool fits(ColumnType type);
}

final class TextValue extends CellValue {
  const TextValue(this.text);

  final String text;

  @override
  bool fits(ColumnType type) => type == ColumnType.text;

  @override
  bool operator ==(Object other) => other is TextValue && other.text == text;

  @override
  int get hashCode => Object.hash(TextValue, text);

  @override
  String toString() => 'TextValue($text)';
}

/// Used by Number, Percent and Quantity columns. For a percentage, 12.5 means
/// 12.5 %; for a quantity, the number is in the unit of its column.
final class NumberValue extends CellValue {
  const NumberValue(this.number);

  final double number;

  @override
  bool fits(ColumnType type) =>
      type == ColumnType.number ||
      type == ColumnType.percent ||
      type == ColumnType.quantity;

  @override
  bool operator ==(Object other) =>
      other is NumberValue && other.number == number;

  @override
  int get hashCode => Object.hash(NumberValue, number);

  @override
  String toString() => 'NumberValue($number)';
}

/// Calendar date, without time or time zone.
final class DateValue extends CellValue {
  DateValue(int year, int month, int day)
    : date = DateTime.utc(year, month, day);

  DateValue.fromDateTime(DateTime value)
    : date = DateTime.utc(value.year, value.month, value.day);

  /// Midnight UTC of that day.
  final DateTime date;

  /// `YYYY-MM-DD` form.
  String get iso =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  // Compiled once: reading a sheet parses every date it holds.
  static final _isoDayPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Expects the `YYYY-MM-DD` form.
  static DateValue? tryParseIso(String input) {
    final match = _isoDayPattern.firstMatch(input.trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final value = DateValue(year, month, day);
    // DateTime normalizes impossible dates (February 31) instead of rejecting
    // them.
    final same =
        value.date.year == year &&
        value.date.month == month &&
        value.date.day == day;
    return same ? value : null;
  }

  @override
  bool fits(ColumnType type) => type == ColumnType.date;

  @override
  bool operator ==(Object other) => other is DateValue && other.date == date;

  @override
  int get hashCode => Object.hash(DateValue, date);

  @override
  String toString() => 'DateValue($iso)';
}

/// A period of the calendar, without time zone, like [DateValue].
///
/// Without time, it covers whole days, from the day of [start] to the day of
/// [end], both included. With time, it runs from the moment [start] to the
/// moment [end], kept to the minute.
final class EventValue extends CellValue {
  /// Throws an [ArgumentError] if [lastDay] comes before [firstDay].
  EventValue.allDay(DateValue firstDay, DateValue lastDay)
    : start = firstDay.date,
      end = lastDay.date,
      hasTime = false {
    _checkOrder();
  }

  /// Throws an [ArgumentError] if [end] comes before [start]. Both are read as
  /// wall-clock times, whatever their time zone.
  EventValue.timed(DateTime start, DateTime end)
    : start = _wallClockToTheMinute(start),
      end = _wallClockToTheMinute(end),
      hasTime = true {
    _checkOrder();
  }

  /// Wall-clock time stored in UTC, so that adding days does not depend on
  /// daylight saving time changes. Midnight of the first day without time.
  final DateTime start;

  /// Midnight of the last day without time.
  final DateTime end;

  final bool hasTime;

  DateValue get firstDay => DateValue.fromDateTime(start);

  /// With time, an event that ends exactly at midnight does not occupy the day
  /// that starts then.
  DateValue get lastDay {
    final endsAtMidnight =
        hasTime && end.isAfter(start) && end.hour == 0 && end.minute == 0;
    return DateValue.fromDateTime(
      endsAtMidnight ? end.subtract(const Duration(days: 1)) : end,
    );
  }

  bool get spansSeveralDays => lastDay != firstDay;

  bool occupies(DateValue day) =>
      !day.date.isBefore(firstDay.date) && !day.date.isAfter(lastDay.date);

  /// Keeps its length and whether it has a time.
  EventValue shiftedBy(Duration offset) => hasTime
      ? EventValue.timed(start.add(offset), end.add(offset))
      : EventValue.allDay(
          DateValue.fromDateTime(start.add(offset)),
          DateValue.fromDateTime(end.add(offset)),
        );

  /// ISO 8601 interval: `2026-12-03/2026-12-05` without time,
  /// `2026-12-03T09:00/2026-12-03T11:30` with.
  String get iso => '${_isoBound(start)}/${_isoBound(end)}';

  String _isoBound(DateTime moment) {
    final day = DateValue.fromDateTime(moment).iso;
    if (!hasTime) return day;
    return '${day}T${moment.hour.toString().padLeft(2, '0')}:'
        '${moment.minute.toString().padLeft(2, '0')}';
  }

  /// Expects the form of [iso]; both bounds must have a time, or neither.
  static EventValue? tryParseIso(String input) {
    final bounds = input.trim().split('/');
    if (bounds.length != 2) return null;
    final firstDay = DateValue.tryParseIso(bounds[0]);
    final lastDay = DateValue.tryParseIso(bounds[1]);
    if (firstDay != null && lastDay != null) {
      return lastDay.date.isBefore(firstDay.date)
          ? null
          : EventValue.allDay(firstDay, lastDay);
    }
    final start = _tryParseIsoMoment(bounds[0]);
    final end = _tryParseIsoMoment(bounds[1]);
    if (start == null || end == null || end.isBefore(start)) return null;
    return EventValue.timed(start, end);
  }

  static final _isoMomentPattern = RegExp(
    r'^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2})$',
  );

  static DateTime? _tryParseIsoMoment(String input) {
    final match = _isoMomentPattern.firstMatch(input.trim());
    if (match == null) return null;
    final day = DateValue.tryParseIso(match.group(1)!);
    final hour = int.parse(match.group(2)!);
    final minute = int.parse(match.group(3)!);
    if (day == null || hour > 23 || minute > 59) return null;
    return day.date.add(Duration(hours: hour, minutes: minute));
  }

  static DateTime _wallClockToTheMinute(DateTime moment) => DateTime.utc(
    moment.year,
    moment.month,
    moment.day,
    moment.hour,
    moment.minute,
  );

  void _checkOrder() {
    if (end.isBefore(start)) {
      throw ArgumentError('An event cannot end before it starts: $iso');
    }
  }

  @override
  bool fits(ColumnType type) => type == ColumnType.event;

  @override
  bool operator ==(Object other) =>
      other is EventValue &&
      other.start == start &&
      other.end == end &&
      other.hasTime == hasTime;

  @override
  int get hashCode => Object.hash(EventValue, start, end, hasTime);

  @override
  String toString() => 'EventValue($iso)';
}

final class DurationValue extends CellValue {
  const DurationValue(this.duration);

  final Duration duration;

  @override
  bool fits(ColumnType type) => type == ColumnType.duration;

  @override
  bool operator ==(Object other) =>
      other is DurationValue && other.duration == duration;

  @override
  int get hashCode => Object.hash(DurationValue, duration);

  @override
  String toString() => 'DurationValue($duration)';
}

/// A single-category column holds exactly one.
///
/// The order the categories are given in is not kept: a cell shows them in
/// the order its column defines them.
final class CategoryValue extends CellValue {
  CategoryValue(
    Iterable<String> categoryIds, {
    Iterable<String> namesOfNewCategories = const [],
  }) : categoryIds = List.unmodifiable(
         categoryIds.length < 2 ? categoryIds : categoryIds.toSet().sorted(),
       ),
       namesOfNewCategories = List.unmodifiable(namesOfNewCategories);

  CategoryValue.single(String categoryId) : this([categoryId]);

  /// What an entry gives when it names categories its column does not define
  /// yet.
  CategoryValue.ofNewCategories(Iterable<String> names)
    : this(const [], namesOfNewCategories: names);

  /// See [Category.id]. One that its column does not define is that of a
  /// deleted category, left in the cell: it counts for nothing.
  ///
  /// Sorted, without repetition, whatever the order they are given in.
  final List<String> categoryIds;

  /// The categories an entry names and its column does not define yet. Only a
  /// value on its way to `WorkbookService` has some: writing it defines them,
  /// in this order, and the stored value holds their identifiers.
  final List<String> namesOfNewCategories;

  @override
  bool fits(ColumnType type) =>
      type == ColumnType.multiCategory ||
      (type == ColumnType.singleCategory &&
          categoryIds.length + namesOfNewCategories.length == 1);

  @override
  bool operator ==(Object other) =>
      other is CategoryValue &&
      const ListEquality<String>().equals(other.categoryIds, categoryIds) &&
      const ListEquality<String>().equals(
        other.namesOfNewCategories,
        namesOfNewCategories,
      );

  @override
  int get hashCode => Object.hash(
    CategoryValue,
    const ListEquality<String>().hash(categoryIds),
    const ListEquality<String>().hash(namesOfNewCategories),
  );

  @override
  String toString() => namesOfNewCategories.isEmpty
      ? 'CategoryValue($categoryIds)'
      : 'CategoryValue($categoryIds, new: $namesOfNewCategories)';
}

final class BoolValue extends CellValue {
  // ignore: avoid_positional_boolean_parameters
  const BoolValue(this.value);

  final bool value;

  @override
  bool fits(ColumnType type) => type == ColumnType.boolean;

  @override
  bool operator ==(Object other) => other is BoolValue && other.value == value;

  @override
  int get hashCode => Object.hash(BoolValue, value);

  @override
  String toString() => 'BoolValue($value)';
}

/// The rows belong to another sheet.
///
/// The order the rows are given in is not kept: a cell shows them in the
/// order of their sheet (see `rowIdsInSheetOrder`).
final class ReferenceValue extends CellValue {
  ReferenceValue(Iterable<RowId> rowIds)
    : rowIds = List.unmodifiable(
        rowIds.length < 2 ? rowIds : rowIds.toSet().sortedBy((id) => id.value),
      );

  /// Sorted, without repetition, whatever the order they are given in.
  final List<RowId> rowIds;

  @override
  bool fits(ColumnType type) => type == ColumnType.reference;

  @override
  bool operator ==(Object other) =>
      other is ReferenceValue &&
      const ListEquality<RowId>().equals(other.rowIds, rowIds);

  @override
  int get hashCode =>
      Object.hash(ReferenceValue, const ListEquality<RowId>().hash(rowIds));

  @override
  String toString() => 'ReferenceValue($rowIds)';
}
