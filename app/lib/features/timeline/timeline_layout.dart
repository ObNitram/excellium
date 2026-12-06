import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show immutable;

import '../../shared/dates.dart';
import '../calendar/calendar_layout.dart';
import '../calendar/calendar_month.dart' show abbreviatedWeekdays;

/// The unit of the axis: a column per day, per week or per month.
enum TimelineScale { days, weeks, months }

/// A unit of the axis, or a month or a year above them.
typedef TimelineUnit = ({DateValue first, int days, String label});

/// The days shown, from [first] on, for [dayCount] days: two weeks by day,
/// twelve weeks by week, twelve months by month.
@immutable
final class TimelineRange {
  const TimelineRange._(this.scale, this.first, this.dayCount);

  /// Starts on the Monday of [day], or on the first of its month.
  factory TimelineRange.from(TimelineScale scale, DateValue day) {
    switch (scale) {
      case TimelineScale.days:
        return TimelineRange._(scale, mondayOf(day), 14);
      case TimelineScale.weeks:
        return TimelineRange._(scale, mondayOf(day), 12 * 7);
      case TimelineScale.months:
        final first = DateValue(day.date.year, day.date.month, 1);
        final after = DateValue(day.date.year, day.date.month + 12, 1);
        return TimelineRange._(
          scale,
          first,
          after.date.difference(first.date).inDays,
        );
    }
  }

  final TimelineScale scale;
  final DateValue first;
  final int dayCount;

  /// By whole columns of the axis: a range by day may then start on any day.
  TimelineRange movedBy(int columns) => switch (scale) {
    TimelineScale.days => TimelineRange._(
      scale,
      addDays(first, columns),
      dayCount,
    ),
    TimelineScale.weeks => TimelineRange._(
      scale,
      addDays(first, 7 * columns),
      dayCount,
    ),
    TimelineScale.months => TimelineRange.from(
      scale,
      DateValue(first.date.year, first.date.month + columns, 1),
    ),
  };

  DateValue get last => addDays(first, dayCount - 1);

  /// Midnight after [last].
  DateTime get end => first.date.add(Duration(days: dayCount));

  bool contains(DateValue day) =>
      !day.date.isBefore(first.date) && !day.date.isAfter(last.date);

  /// From midnight of [first], in days: a moment with a time falls between
  /// two days.
  double daysTo(DateTime moment) =>
      moment.difference(first.date).inMinutes / Duration.minutesPerDay;

  /// "30 nov. – 13 déc. 2026", or "Décembre 2026 – novembre 2027" by month.
  String get label => scale == TimelineScale.months
      ? '${monthLabel(first.date)} – ${monthLabel(last.date).toLowerCase()}'
      : periodLabel(first.date, last.date);

  /// The columns of the axis: "lun. 30" by day, "30 nov." for the Monday of a
  /// week, "janv." by month.
  List<TimelineUnit> get units {
    final units = <TimelineUnit>[];
    var start = first;
    while (start.date.isBefore(end)) {
      final next = switch (scale) {
        TimelineScale.days => addDays(start, 1),
        TimelineScale.weeks => addDays(start, 7),
        TimelineScale.months => DateValue(
          start.date.year,
          start.date.month + 1,
          1,
        ),
      };
      units.add((
        first: start,
        days: next.date.difference(start.date).inDays,
        label: switch (scale) {
          TimelineScale.days =>
            '${abbreviatedWeekdays[start.date.weekday - 1]} '
                '${start.date.day}',
          TimelineScale.weeks =>
            '${start.date.day} ${shortMonthNames[start.date.month - 1]}',
          TimelineScale.months => shortMonthNames[start.date.month - 1],
        },
      ));
      start = next;
    }
    return units;
  }

  /// Above the units: the months, by day and by week; the years, by month. Those
  /// at the edges are cut to the range.
  List<TimelineUnit> get groups {
    final groups = <TimelineUnit>[];
    var start = first;
    while (start.date.isBefore(end)) {
      final next = scale == TimelineScale.months
          ? DateValue(start.date.year + 1, 1, 1)
          : DateValue(start.date.year, start.date.month + 1, 1);
      final cut = next.date.isAfter(end) ? DateValue.fromDateTime(end) : next;
      groups.add((
        first: start,
        days: cut.date.difference(start.date).inDays,
        label: scale == TimelineScale.months
            ? '${start.date.year}'
            : monthLabel(start.date),
      ));
      start = next;
    }
    return groups;
  }
}

/// Where a row lies on the range, in days from its start: a bar cut at the
/// edges, a single day for a date (a milestone), or nothing when it lies
/// outside, before or after.
sealed class TimelinePlace {
  const TimelinePlace();
}

final class TimelineBar extends TimelinePlace {
  const TimelineBar({
    required this.start,
    required this.end,
    required this.cutBefore,
    required this.cutAfter,
  });

  final double start;
  final double end;
  final bool cutBefore;
  final bool cutAfter;
}

/// [center] is the middle of its day.
final class TimelineMilestone extends TimelinePlace {
  const TimelineMilestone(this.center);

  final double center;
}

final class TimelineBefore extends TimelinePlace {
  const TimelineBefore();
}

final class TimelineAfter extends TimelinePlace {
  const TimelineAfter();
}

/// Whole days go from midnight of the first to midnight after the last; a
/// period with a time, from moment to moment.
TimelinePlace placeOf(
  EventValue period,
  TimelineRange range, {
  required bool milestone,
}) {
  final start = period.hasTime ? period.start : period.firstDay.date;
  final end = period.hasTime
      ? period.end
      : period.lastDay.date.add(const Duration(days: 1));
  final rangeStart = range.first.date;
  if (!start.isBefore(range.end)) return const TimelineAfter();
  final endsBeforeRange =
      end.isBefore(rangeStart) || (end == rangeStart && end != start);
  if (endsBeforeRange) return const TimelineBefore();
  if (milestone) {
    return TimelineMilestone(range.daysTo(period.firstDay.date) + 0.5);
  }
  return TimelineBar(
    start: math.max(0, range.daysTo(start)),
    end: math.min(range.dayCount.toDouble(), range.daysTo(end)),
    cutBefore: start.isBefore(rangeStart),
    cutAfter: end.isAfter(range.end),
  );
}

/// Like [placeOf], for a row being dragged: past an edge of the range, it stays
/// at that edge, as a sliver of bar or half a milestone. Replaced by an arrow,
/// the bar or the milestone would take the drag away with it.
TimelinePlace draggedPlaceOf(
  EventValue period,
  TimelineRange range, {
  required bool milestone,
}) {
  final place = placeOf(period, range, milestone: milestone);
  final edge = switch (place) {
    TimelineBefore() => 0.0,
    TimelineAfter() => range.dayCount.toDouble(),
    TimelineBar() || TimelineMilestone() => null,
  };
  if (edge == null) return place;
  if (milestone) return TimelineMilestone(edge);
  return TimelineBar(
    start: edge,
    end: edge,
    cutBefore: place is TimelineBefore,
    cutAfter: place is TimelineAfter,
  );
}

/// The day of [range] at [days] from its start, kept within it.
DateValue dayAt(TimelineRange range, double days) =>
    addDays(range.first, days.floor().clamp(0, range.dayCount - 1));

/// "4 déc.", "4 – 6 déc.", "28 nov. – 3 déc.", "4 déc., 09:00 – 11:30" or
/// "4 déc. 22:00 – 5 déc. 02:00": the year is only written when it is not the
/// one of [year].
String shortPeriodLabel(EventValue period, {required int year}) {
  final first = period.firstDay.date;
  final endDay = DateValue.fromDateTime(period.end).date;
  String day(DateTime date) => shortDate(date, year: year);
  if (period.hasTime) {
    final start = eventTimeText(period.start);
    final end = eventTimeText(period.end);
    if (period.end == period.start) return '${day(first)}, $start';
    return endDay == first
        ? '${day(first)}, $start – $end'
        : '${day(first)} $start – ${day(endDay)} $end';
  }
  final last = period.lastDay.date;
  if (last == first) return day(first);
  if (first.year == last.year && first.month == last.month) {
    return '${first.day} – ${day(last)}';
  }
  return '${day(first)} – ${day(last)}';
}
