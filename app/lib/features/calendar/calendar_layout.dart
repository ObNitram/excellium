import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show immutable;

/// A row placed on the calendar. The value of a Date column is a period of a
/// single whole day.
@immutable
final class CalendarItem {
  const CalendarItem({
    required this.row,
    required this.title,
    required this.period,
  });

  final SheetRow row;
  final String title;
  final EventValue period;

  bool get placedAtItsTime => isPlacedAtItsTime(period);

  int get startMinute => minutesOfDay(period).start;
  int get endMinute => minutesOfDay(period).end;

  /// The rows are ordered by first day, the longest first, those over whole
  /// days before those with a time, then by start and by row.
  static int compare(CalendarItem a, CalendarItem b) {
    final byFirstDay = a.period.firstDay.date.compareTo(b.period.firstDay.date);
    if (byFirstDay != 0) return byFirstDay;
    final byLength = _days(b).compareTo(_days(a));
    if (byLength != 0) return byLength;
    if (a.period.hasTime != b.period.hasTime) return a.period.hasTime ? 1 : -1;
    final byStart = a.period.start.compareTo(b.period.start);
    if (byStart != 0) return byStart;
    return a.row.position.compareTo(b.row.position);
  }

  static int _days(CalendarItem item) =>
      item.period.lastDay.date.difference(item.period.firstDay.date).inDays;
}

/// Placed at its time in the hours of the week, rather than as a bar over its
/// days.
bool isPlacedAtItsTime(EventValue period) =>
    period.hasTime && !period.spansSeveralDays;

/// From midnight of the first day of [period]: 1440 for a period that ends at
/// the midnight that follows.
({int start, int end}) minutesOfDay(EventValue period) => (
  start: period.start.difference(period.firstDay.date).inMinutes,
  end: period.end.difference(period.firstDay.date).inMinutes,
);

/// How short a period with a time gets when its end is moved.
const Duration shortestTimedPeriod = Duration(minutes: 15);

/// [period] lengthened or shortened so that its last day is [day], never
/// before its first day. With a time, the end keeps its time of day, and once
/// moved stays at least [shortestTimedPeriod] after the start.
EventValue endingOn(EventValue period, DateValue day) {
  final lastDay = day.date.isBefore(period.firstDay.date)
      ? period.firstDay
      : day;
  if (lastDay == period.lastDay) return period;
  if (!period.hasTime) return EventValue.allDay(period.firstDay, lastDay);
  final end = lastDay.date.add(period.end.difference(period.lastDay.date));
  final earliest = period.start.add(shortestTimedPeriod);
  return EventValue.timed(
    period.start,
    end.isBefore(earliest) ? earliest : end,
  );
}

/// [period] lengthened or shortened so that its first day is [day], never
/// after its last day. With a time, the start keeps its time of day, and once
/// moved stays at least [shortestTimedPeriod] before the end.
EventValue startingOn(EventValue period, DateValue day) {
  final firstDay = day.date.isAfter(period.lastDay.date) ? period.lastDay : day;
  if (firstDay == period.firstDay) return period;
  if (!period.hasTime) return EventValue.allDay(firstDay, period.lastDay);
  final start = firstDay.date.add(
    period.start.difference(period.firstDay.date),
  );
  final latest = period.end.subtract(shortestTimedPeriod);
  return EventValue.timed(start.isAfter(latest) ? latest : start, period.end);
}

/// The Monday of the week of [day].
DateValue mondayOf(DateValue day) => DateValue.fromDateTime(
  day.date.subtract(Duration(days: day.date.weekday - 1)),
);

DateValue addDays(DateValue day, int days) =>
    DateValue.fromDateTime(day.date.add(Duration(days: days)));

/// The part of a row that lies in a week, on its lane: the lowest one free on
/// all its days.
@immutable
final class WeekBar {
  const WeekBar({
    required this.item,
    required this.firstColumn,
    required this.lastColumn,
    required this.lane,
    required this.daysBeforeThisWeek,
    required this.daysAfterThisWeek,
  });

  final CalendarItem item;

  /// From 0 for Monday to 6 for Sunday.
  final int firstColumn;
  final int lastColumn;
  final int lane;

  /// Days of the row in the previous weeks.
  final int daysBeforeThisWeek;

  /// Days of the row in the following weeks.
  final int daysAfterThisWeek;

  /// The row started in a previous week.
  bool get continuesBefore => daysBeforeThisWeek > 0;

  /// The row ends in a following week.
  bool get continuesAfter => daysAfterThisWeek > 0;

  bool covers(int column) => column >= firstColumn && column <= lastColumn;
}

/// The bars of [items] in the week of [monday]: those that occupy none of its
/// days are left out.
List<WeekBar> weekBars(Iterable<CalendarItem> items, DateValue monday) {
  final sunday = addDays(monday, 6);
  final inWeek = [
    for (final item in items)
      if (!item.period.lastDay.date.isBefore(monday.date) &&
          !item.period.firstDay.date.isAfter(sunday.date))
        item,
  ]..sort(CalendarItem.compare);

  final lanesTakenByColumn = List.generate(7, (_) => <int>{});
  final bars = <WeekBar>[];
  for (final item in inWeek) {
    final firstColumn = math.max(
      0,
      item.period.firstDay.date.difference(monday.date).inDays,
    );
    final lastColumn = math.min(
      6,
      item.period.lastDay.date.difference(monday.date).inDays,
    );
    var lane = 0;
    while ([
      for (var column = firstColumn; column <= lastColumn; column++) column,
    ].any((column) => lanesTakenByColumn[column].contains(lane))) {
      lane++;
    }
    for (var column = firstColumn; column <= lastColumn; column++) {
      lanesTakenByColumn[column].add(lane);
    }
    bars.add(
      WeekBar(
        item: item,
        firstColumn: firstColumn,
        lastColumn: lastColumn,
        lane: lane,
        daysBeforeThisWeek: math.max(
          0,
          monday.date.difference(item.period.firstDay.date).inDays,
        ),
        daysAfterThisWeek: math.max(
          0,
          item.period.lastDay.date.difference(sunday.date).inDays,
        ),
      ),
    );
  }
  return bars;
}

/// What fits of a week when each day has room for [slots] lanes.
typedef FittedWeek = ({
  List<WeekBar> shown,

  /// By day: the rows left out, announced by "+ N autres".
  List<int> hiddenByColumn,
});

/// A day whose rows do not all fit keeps its last slot to announce the rest. A
/// bar is only shown if its lane is shown on all its days.
FittedWeek fitWeek(List<WeekBar> bars, int slots) {
  final lanesNeeded = List.filled(7, 0);
  for (final bar in bars) {
    for (var column = bar.firstColumn; column <= bar.lastColumn; column++) {
      lanesNeeded[column] = math.max(lanesNeeded[column], bar.lane + 1);
    }
  }
  final shownLanes = [
    for (final needed in lanesNeeded)
      needed <= slots ? slots : math.max(0, slots - 1),
  ];

  // Hiding a bar may leave a day with rows to announce, which takes the slot of
  // another bar: repeated until nothing changes.
  while (true) {
    final shown = <WeekBar>[];
    final hidden = List.filled(7, 0);
    for (final bar in bars) {
      final fits = [
        for (var column = bar.firstColumn; column <= bar.lastColumn; column++)
          column,
      ].every((column) => bar.lane < shownLanes[column]);
      if (fits) {
        shown.add(bar);
      } else {
        for (var column = bar.firstColumn; column <= bar.lastColumn; column++) {
          hidden[column]++;
        }
      }
    }
    var changed = false;
    for (var column = 0; column < 7; column++) {
      if (hidden[column] > 0 && shownLanes[column] == slots && slots > 0) {
        shownLanes[column] = slots - 1;
        changed = true;
      }
    }
    if (!changed) return (shown: shown, hiddenByColumn: hidden);
  }
}

/// A row placed at its time in a day of the week, side by side with those it
/// overlaps.
typedef TimedBlock = ({
  CalendarItem item,

  /// Of the rows that overlap, directly or through others: this one is in
  /// [side] of [sides].
  int side,
  int sides,
});

/// [minimumMinutes] is the height given to a short row, which then overlaps
/// those that start under it.
List<TimedBlock> timedBlocks(
  Iterable<CalendarItem> itemsOfOneDay, {
  required int minimumMinutes,
}) {
  int shownEnd(CalendarItem item) =>
      math.max(item.endMinute, item.startMinute + minimumMinutes);

  final sorted = itemsOfOneDay.toList()
    ..sort((a, b) {
      final byStart = a.startMinute.compareTo(b.startMinute);
      if (byStart != 0) return byStart;
      final byEnd = shownEnd(b).compareTo(shownEnd(a));
      return byEnd != 0 ? byEnd : a.row.position.compareTo(b.row.position);
    });

  final blocks = <TimedBlock>[];
  var group = <({CalendarItem item, int side})>[];
  var sideEnds = <int>[];
  var groupEnd = -1;

  void closeGroup() {
    for (final placed in group) {
      blocks.add((
        item: placed.item,
        side: placed.side,
        sides: sideEnds.length,
      ));
    }
    group = [];
    sideEnds = [];
  }

  for (final item in sorted) {
    if (item.startMinute >= groupEnd) closeGroup();
    var side = sideEnds.indexWhere((end) => end <= item.startMinute);
    if (side == -1) {
      side = sideEnds.length;
      sideEnds.add(shownEnd(item));
    } else {
      sideEnds[side] = shownEnd(item);
    }
    group.add((item: item, side: side));
    groupEnd = math.max(groupEnd, shownEnd(item));
  }
  closeGroup();
  return blocks;
}
