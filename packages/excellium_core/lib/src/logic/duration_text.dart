/// The one way a duration is written and read, by a Duration cell as by a
/// formula: `1 j 2 h 30 min`.
library;

import '../model/style.dart';

const _spaces = r'[ \u00a0\u202f]';
const _amount = r'\d+(?:[.,]\d+)?';

/// The unit words, the longest first so that `min` is not read as `m`.
const _secondsPerUnit = {
  'semaines': 7 * Duration.secondsPerDay,
  'semaine': 7 * Duration.secondsPerDay,
  'weeks': 7 * Duration.secondsPerDay,
  'week': 7 * Duration.secondsPerDay,
  'sem': 7 * Duration.secondsPerDay,
  'jours': Duration.secondsPerDay,
  'jour': Duration.secondsPerDay,
  'days': Duration.secondsPerDay,
  'day': Duration.secondsPerDay,
  'j': Duration.secondsPerDay,
  'd': Duration.secondsPerDay,
  'heures': Duration.secondsPerHour,
  'heure': Duration.secondsPerHour,
  'hours': Duration.secondsPerHour,
  'hour': Duration.secondsPerHour,
  'hrs': Duration.secondsPerHour,
  'hr': Duration.secondsPerHour,
  'h': Duration.secondsPerHour,
  'minutes': Duration.secondsPerMinute,
  'minute': Duration.secondsPerMinute,
  'mins': Duration.secondsPerMinute,
  'min': Duration.secondsPerMinute,
  'mn': Duration.secondsPerMinute,
  'm': Duration.secondsPerMinute,
  'secondes': 1,
  'seconde': 1,
  'seconds': 1,
  'second': 1,
  'secs': 1,
  'sec': 1,
  's': 1,
};

/// A unit is not followed by a letter: `2 mois` is not 2 minutes then `ois`.
final _part = RegExp(
  '($_amount)$_spaces*(${_secondsPerUnit.keys.join('|')})(?![\\p{L}_])',
  caseSensitive: false,
  unicode: true,
);

/// Between two parts: spaces, a comma or `et`, as in `1 jour, 2 heures et 5
/// minutes`. A comma glued to digits is a decimal comma, not a separator.
final _separator = RegExp(
  '(?:,$_spaces+|$_spaces+(?:et$_spaces+)?)?',
  caseSensitive: false,
);

/// The minutes of `2h30` or `2 h 30`, written without their unit.
final _minutesAfterHours = RegExp(
  '$_spaces*(\\d+)(?![\\p{L}\\p{N}_.,:])',
  unicode: true,
);

/// `1:30` or `26:30:15`: hours, then minutes and seconds on two digits each.
final _clock = RegExp(
  r'(\d+):(\d{2})(?::(\d{2}))?(?![\p{L}\p{N}_.,:])',
  unicode: true,
);

/// The duration written in [source] from [start], and the index right after
/// it; `null` if no duration starts there.
///
/// The amounts are free, and can be decimal: `1 jour 48 heures 62 minutes`,
/// `1j2h120m`, `1,5 h`, `90 min`, `2h30`, `1:30`. The units, in French or in
/// English, can come in any order. The total is rounded to the second. A
/// leading sign is not read: in a formula, it is the minus operator.
({Duration duration, int end})? readDurationAt(String source, int start) {
  if (_clock.matchAsPrefix(source, start) case final clock?) {
    final minutes = int.parse(clock[2]!);
    final seconds = int.parse(clock[3] ?? '0');
    if (minutes >= 60 || seconds >= 60) return null;
    return (
      duration: Duration(
        hours: int.parse(clock[1]!),
        minutes: minutes,
        seconds: seconds,
      ),
      end: clock.end,
    );
  }

  var seconds = 0.0;
  var end = start;
  var position = start;
  int? secondsPerLastUnit;
  for (
    var part = _part.matchAsPrefix(source, position);
    part != null;
    part = _part.matchAsPrefix(source, position)
  ) {
    secondsPerLastUnit = _secondsPerUnit[part[2]!.toLowerCase()]!;
    seconds += double.parse(part[1]!.replaceAll(',', '.')) * secondsPerLastUnit;
    end = part.end;
    position = _separator.matchAsPrefix(source, end)?.end ?? end;
  }
  if (secondsPerLastUnit == null) return null;
  if (secondsPerLastUnit == Duration.secondsPerHour) {
    if (_minutesAfterHours.matchAsPrefix(source, end) case final minutes?) {
      seconds += int.parse(minutes[1]!) * Duration.secondsPerMinute;
      end = minutes.end;
    }
  }
  return (duration: Duration(seconds: seconds.round()), end: end);
}

/// The whole of [text] as a duration, which may start with a minus sign;
/// `null` if it is not one. See [readDurationAt].
Duration? parseDuration(String text) {
  final trimmed = text.trim();
  final negative = trimmed.startsWith('-') || trimmed.startsWith('−');
  final unsigned = negative ? trimmed.substring(1).trimLeft() : trimmed;
  final read = readDurationAt(unsigned, 0);
  if (read == null || read.end != unsigned.length) return null;
  return negative ? -read.duration : read.duration;
}

/// `1 j 2 h 30 min 15 s` with [DurationDisplay.automatic]: hours below 24,
/// minutes and seconds below 60, the rest in days, the parts that are zero
/// left out. A hidden part is counted in the next smaller part shown, and what
/// is below the smallest part shown is cut off. When every part shown is zero,
/// the smallest one is written: `0 s`. [parseDuration] reads it back.
String durationText(
  Duration duration, [
  DurationDisplay display = DurationDisplay.automatic,
]) {
  final shownParts = [
    for (final part in DurationPart.values)
      if (display.of(part) != DurationPartDisplay.hidden) part,
  ];
  if (shownParts.isEmpty) return durationText(duration);
  var rest = duration.inMicroseconds.abs();
  var anyPartNotZero = false;
  final written = <String>[];
  for (final part in shownParts) {
    final microsecondsPerPart = _microsecondsPer(part);
    final amount = rest ~/ microsecondsPerPart;
    rest -= amount * microsecondsPerPart;
    if (amount != 0) anyPartNotZero = true;
    if (amount != 0 || display.of(part) == DurationPartDisplay.always) {
      written.add('$amount ${durationPartSymbol(part)}');
    }
  }
  if (written.isEmpty) written.add('0 ${durationPartSymbol(shownParts.last)}');
  final sign = duration.isNegative && anyPartNotZero ? '-' : '';
  return '$sign${written.join(' ')}';
}

String durationPartSymbol(DurationPart part) => switch (part) {
  DurationPart.days => 'j',
  DurationPart.hours => 'h',
  DurationPart.minutes => 'min',
  DurationPart.seconds => 's',
};

int _microsecondsPer(DurationPart part) => switch (part) {
  DurationPart.days => Duration.microsecondsPerDay,
  DurationPart.hours => Duration.microsecondsPerHour,
  DurationPart.minutes => Duration.microsecondsPerMinute,
  DurationPart.seconds => Duration.microsecondsPerSecond,
};
