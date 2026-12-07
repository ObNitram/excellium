import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';

/// In the order in which the help suggests them, after the other functions.
const List<FormulaFunction> dateFunctions = [
  DateFromPartsFunction(),
  DayOfMonthFunction(),
  MonthFunction(),
  YearFunction(),
  WeekdayFunction(),
  IsoWeekNumberFunction(),
  HourFunction(),
  MinuteFunction(),
  ShiftMonthsFunction(),
  EndOfMonthFunction(),
  DaysBetweenFunction(),
  DateDifferenceFunction(),
  WorkingDaysBetweenFunction(),
  AfterWorkingDaysFunction(),
  EventStartFunction(),
  EventEndFunction(),
  EventDurationFunction(),
  TodayFunction(),
  NowFunction(),
];

const _date = FormulaParameterInfo('date', FormulaParameterType.date);

/// Excel's DATE: `Date(2026; 14; 1)` is February 1, 2027, as the months and
/// days beyond the end carry over.
final class DateFromPartsFunction extends RowFunction {
  const DateFromPartsFunction();

  @override
  String get name => 'Date';

  @override
  String get example => 'Date(2026; 12; 31)';

  @override
  String get description =>
      'Forme une date à partir d\'une année, d\'un mois et d\'un jour.';

  @override
  FormulaParameterInfo get valueParameter =>
      const FormulaParameterInfo('année', FormulaParameterType.integer);

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('mois', FormulaParameterType.integer),
    FormulaParameterInfo('jour', FormulaParameterType.integer),
  ];

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.date;

  @override
  double? compute(double value, List<double> parameters) => _inDays(
    DateTime.utc(value.round(), parameters[0].round(), parameters[1].round()),
  );
}

final class DayOfMonthFunction extends _DatePartFunction {
  const DayOfMonthFunction();

  @override
  String get name => 'Jour';

  @override
  List<String> get aliases => const ['DAY'];

  @override
  String get example => 'Jour(Échéance)';

  @override
  String get description => 'Donne le jour du mois de chaque date, de 1 à 31.';

  @override
  int part(DateTime moment) => moment.day;
}

final class MonthFunction extends _DatePartFunction {
  const MonthFunction();

  @override
  String get name => 'Mois';

  @override
  List<String> get aliases => const ['MONTH'];

  @override
  String get example => 'Mois(Échéance)';

  @override
  String get description => 'Donne le mois de chaque date, de 1 à 12.';

  @override
  int part(DateTime moment) => moment.month;
}

final class YearFunction extends _DatePartFunction {
  const YearFunction();

  @override
  String get name => 'Année';

  @override
  List<String> get aliases => const ['YEAR'];

  @override
  String get example => 'Année(Échéance)';

  @override
  String get description => 'Donne l\'année de chaque date.';

  @override
  int part(DateTime moment) => moment.year;
}

/// As in Excel, the week starts on Sunday unless the type says otherwise: 1,
/// the default, numbers from Sunday (1) to Saturday (7); 2 from Monday (1) to
/// Sunday (7); 3 from Monday (0) to Sunday (6). Another type gives nothing.
final class WeekdayFunction extends RowFunction {
  const WeekdayFunction();

  @override
  String get name => 'Joursem';

  @override
  List<String> get aliases => const ['WEEKDAY'];

  @override
  String get example => 'Joursem(Échéance; 2)';

  @override
  String get description =>
      'Donne le jour de la semaine de chaque date, de 1 le dimanche à 7 le '
      'samedi ; avec 2 en second, de 1 le lundi à 7 le dimanche.';

  @override
  FormulaParameterInfo get valueParameter => _date;

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('type', FormulaParameterType.integer, optional: true),
  ];

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) {
    // DateTime numbers from Monday (1) to Sunday (7).
    final mondayFirst = _moment(value).weekday;
    final numbered = switch (parameters.isEmpty
        ? 1
        : parameters.first.round()) {
      1 => mondayFirst % 7 + 1,
      2 => mondayFirst,
      3 => mondayFirst - 1,
      _ => null,
    };
    return numbered?.toDouble();
  }
}

/// ISO 8601: the week starts on Monday, and the first week of the year is the
/// one with its first Thursday.
final class IsoWeekNumberFunction extends _DatePartFunction {
  const IsoWeekNumberFunction();

  @override
  String get name => 'No.Semaine.Iso';

  @override
  List<String> get aliases => const ['ISOWEEKNUM'];

  @override
  String get example => 'No.Semaine.Iso(Échéance)';

  @override
  String get description =>
      'Donne le numéro de semaine de chaque date, de 1 à 53, les semaines '
      'commençant le lundi comme en France.';

  @override
  int part(DateTime moment) {
    final day = DateTime.utc(moment.year, moment.month, moment.day);
    // The week belongs to the year of its Thursday.
    final thursday = day.add(Duration(days: DateTime.thursday - day.weekday));
    final firstOfItsYear = DateTime.utc(thursday.year);
    return thursday.difference(firstOfItsYear).inDays ~/ 7 + 1;
  }
}

final class HourFunction extends _DatePartFunction {
  const HourFunction();

  @override
  String get name => 'Heure';

  @override
  List<String> get aliases => const ['HOUR'];

  @override
  String get example => 'Heure(Début(Réunion))';

  @override
  String get description =>
      'Donne l\'heure de chaque moment, de 0 à 23 ; 0 pour une date sans '
      'heure.';

  @override
  int part(DateTime moment) => moment.hour;
}

final class MinuteFunction extends _DatePartFunction {
  const MinuteFunction();

  @override
  String get name => 'Minute';

  @override
  String get example => 'Minute(Début(Réunion))';

  @override
  String get description =>
      'Donne les minutes de chaque moment, de 0 à 59 ; 0 pour une date sans '
      'heure.';

  @override
  int part(DateTime moment) => moment.minute;
}

/// As Excel's EDATE: a day that the target month does not have becomes its
/// last one.
final class ShiftMonthsFunction extends RowFunction {
  const ShiftMonthsFunction();

  @override
  String get name => 'Mois.Décaler';

  @override
  List<String> get aliases => const ['EDATE'];

  @override
  String get example => 'Mois.Décaler(Début; 3)';

  @override
  String get description =>
      'Décale chaque date du nombre de mois donné en second, en arrière s\'il '
      'est négatif : le 31 janvier plus un mois donne le dernier jour de '
      'février.';

  @override
  FormulaParameterInfo get valueParameter => _date;

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('mois', FormulaParameterType.integer),
  ];

  @override
  double? compute(double value, List<double> parameters) {
    final day = _moment(value);
    final firstOfTargetMonth = DateTime.utc(
      day.year,
      day.month + parameters.first.round(),
    );
    final lastDayOfTargetMonth = _lastDayOfMonth(firstOfTargetMonth).day;
    return _inDays(
      DateTime.utc(
        firstOfTargetMonth.year,
        firstOfTargetMonth.month,
        day.day < lastDayOfTargetMonth ? day.day : lastDayOfTargetMonth,
      ),
    );
  }
}

/// Excel's EOMONTH, whose number of months is optional here.
final class EndOfMonthFunction extends RowFunction {
  const EndOfMonthFunction();

  @override
  String get name => 'Fin.Mois';

  @override
  List<String> get aliases => const ['EOMONTH'];

  @override
  String get example => 'Fin.Mois(Échéance)';

  @override
  String get description =>
      'Donne le dernier jour du mois de chaque date, ou d\'un mois décalé du '
      'nombre donné en second.';

  @override
  FormulaParameterInfo get valueParameter => _date;

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('mois', FormulaParameterType.integer, optional: true),
  ];

  @override
  double? compute(double value, List<double> parameters) {
    final day = _moment(value);
    final months = parameters.isEmpty ? 0 : parameters.first.round();
    return _inDays(_lastDayOfMonth(DateTime.utc(day.year, day.month + months)));
  }
}

/// Excel's DAYS, with the end first: the time of day does not count.
final class DaysBetweenFunction extends RowFunction {
  const DaysBetweenFunction();

  @override
  String get name => 'Jours';

  @override
  List<String> get aliases => const ['DAYS'];

  @override
  String get example => 'Jours(Fin; Début)';

  @override
  String get description =>
      'Compte les jours qui séparent la date donnée en second de la première, '
      'négatif si elle vient après.';

  @override
  FormulaParameterInfo get valueParameter =>
      const FormulaParameterInfo('fin', FormulaParameterType.date);

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('début', FormulaParameterType.date),
  ];

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) =>
      value.floorToDouble() - parameters.first.floorToDouble();
}

/// Excel's DATEDIF: whole years, months or days from the first date to the
/// second, nothing when the second comes first. Its unit is Excel's (`"y"`,
/// `"m"`, `"d"`, `"md"`, `"ym"`, `"yd"`) or its French form (`"a"`, `"m"`,
/// `"j"`, `"mj"`, `"am"`, `"aj"`).
final class DateDifferenceFunction extends TextFunction {
  const DateDifferenceFunction();

  @override
  String get name => 'Datedif';

  @override
  List<String> get aliases => const ['DATEDIF'];

  @override
  String get example => 'Datedif(Début; Aujourdhui(); "m")';

  @override
  String get description =>
      'Compte les années ("a"), les mois ("m") ou les jours ("j") pleins '
      'entre deux dates ; "mj", "am" et "aj" ne comptent que ce qui dépasse '
      'les mois ou les années pleins.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('début', FormulaParameterType.date),
    FormulaParameterInfo('fin', FormulaParameterType.date),
    FormulaParameterInfo('unité', FormulaParameterType.text),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double? compute(List<Object?> arguments) {
    final start = _moment((arguments[0]! as double).floorToDouble());
    final end = _moment((arguments[1]! as double).floorToDouble());
    if (start.isAfter(end)) return null;
    // A month is whole once its day is reached again: from January 31 to
    // February 28 is not one.
    final wholeMonths =
        (end.year - start.year) * DateTime.monthsPerYear +
        end.month -
        start.month -
        (end.day < start.day ? 1 : 0);
    int daysAfter(int months) =>
        end.difference(_shiftedByMonths(start, months)).inDays;
    final result = switch ((arguments[2]! as String).trim().toLowerCase()) {
      'y' || 'a' => wholeMonths ~/ DateTime.monthsPerYear,
      'm' => wholeMonths,
      'd' || 'j' => end.difference(start).inDays,
      'md' || 'mj' => daysAfter(wholeMonths),
      'ym' || 'am' => wholeMonths % DateTime.monthsPerYear,
      'yd' || 'aj' => daysAfter(
        wholeMonths ~/ DateTime.monthsPerYear * DateTime.monthsPerYear,
      ),
      _ => null,
    };
    return result?.toDouble();
  }
}

/// [day] [months] later, on the last day of the month when it is shorter: one
/// month after January 31 is February 28.
DateTime _shiftedByMonths(DateTime day, int months) {
  final firstOfTargetMonth = DateTime.utc(day.year, day.month + months);
  final lastDay = _lastDayOfMonth(firstOfTargetMonth).day;
  return DateTime.utc(
    firstOfTargetMonth.year,
    firstOfTargetMonth.month,
    day.day < lastDay ? day.day : lastDay,
  );
}

/// Excel's NETWORKDAYS, without holidays: both days count, and an end before
/// the start gives a negative count.
final class WorkingDaysBetweenFunction extends RowFunction {
  const WorkingDaysBetweenFunction();

  @override
  String get name => 'Nb.Jours.Ouvrés';

  @override
  List<String> get aliases => const ['NETWORKDAYS'];

  @override
  String get example => 'Nb.Jours.Ouvrés(Début; Fin)';

  @override
  String get description =>
      'Compte les jours du lundi au vendredi entre chaque date et celle donnée '
      'en second, toutes deux comprises.';

  @override
  FormulaParameterInfo get valueParameter =>
      const FormulaParameterInfo('début', FormulaParameterType.date);

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('fin', FormulaParameterType.date),
  ];

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) {
    final start = _moment(value.floorToDouble());
    final end = _moment(parameters.first.floorToDouble());
    return end.isBefore(start)
        ? -_workingDaysFromTo(end, start).toDouble()
        : _workingDaysFromTo(start, end).toDouble();
  }

  /// [first] and [last] included.
  static int _workingDaysFromTo(DateTime first, DateTime last) {
    final dayCount = last.difference(first).inDays + 1;
    // Any 7 days in a row hold 5 working days.
    final wholeWeeks = dayCount ~/ 7;
    var count = wholeWeeks * 5;
    for (var day = wholeWeeks * 7; day < dayCount; day++) {
      if (_isWorkingDay(first.add(Duration(days: day)))) count++;
    }
    return count;
  }
}

/// Excel's WORKDAY, without holidays: the starting day itself does not count.
final class AfterWorkingDaysFunction extends RowFunction {
  const AfterWorkingDaysFunction();

  @override
  String get name => 'Série.Jour.Ouvré';

  @override
  List<String> get aliases => const ['WORKDAY'];

  @override
  String get example => 'Série.Jour.Ouvré(Début; 10)';

  @override
  String get description =>
      'Donne la date qui vient le nombre de jours ouvrés donné en second après '
      'chaque date, ou avant s\'il est négatif, sans compter les samedis et '
      'les dimanches.';

  @override
  FormulaParameterInfo get valueParameter => _date;

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('jours', FormulaParameterType.integer),
  ];

  @override
  double? compute(double value, List<double> parameters) {
    final workingDays = parameters.first.round();
    final step = workingDays.isNegative ? -1 : 1;
    final remaining = workingDays.abs();
    // Any 7 days in a row hold 5 working days: whole weeks are skipped at
    // once, so that only the last few days are walked through.
    final wholeWeeks = remaining == 0 ? 0 : (remaining - 1) ~/ 5;
    var day = _moment(value.floorToDouble())
        .add(Duration(days: step * 7 * wholeWeeks));
    for (var left = remaining - 5 * wholeWeeks; left > 0;) {
      day = day.add(Duration(days: step));
      if (_isWorkingDay(day)) left--;
    }
    return _inDays(day);
  }
}

final class EventStartFunction extends PeriodFunction {
  const EventStartFunction();

  @override
  String get name => 'Début';

  @override
  String get example => 'Début(Réunion)';

  @override
  String get description =>
      'Donne le début de chaque événement : son premier jour, ou le moment où '
      'il commence.';

  @override
  FormulaUnit get unit => FormulaUnit.date;

  @override
  double? compute(FormulaPeriod period) => period.start;
}

final class EventEndFunction extends PeriodFunction {
  const EventEndFunction();

  @override
  String get name => 'Fin';

  @override
  String get example => 'Fin(Réunion)';

  @override
  String get description =>
      'Donne la fin de chaque événement : son dernier jour, ou le moment où il '
      'se termine.';

  @override
  FormulaUnit get unit => FormulaUnit.date;

  @override
  double? compute(FormulaPeriod period) => period.end;
}

final class EventDurationFunction extends PeriodFunction {
  const EventDurationFunction();

  @override
  String get name => 'Durée';

  @override
  String get example => 'Durée(Réunion)';

  @override
  String get description =>
      'Donne la durée de chaque événement ; un événement sans heure compte '
      '24 h par jour.';

  @override
  FormulaUnit get unit => FormulaUnit.duration;

  @override
  double? compute(FormulaPeriod period) {
    // The last day of an event without time is included.
    final days = period.allDay
        ? period.end - period.start + 1
        : period.end - period.start;
    // Counted to the millisecond: a day is not a round number of them in
    // binary, and 1 h 45 would otherwise give 1.7500000000291 hours.
    final milliseconds = (days * Duration.millisecondsPerDay).round();
    return milliseconds / Duration.millisecondsPerHour;
  }
}

/// The day of the computation, without its time: the clock of the scope.
final class TodayFunction extends ValueFunction {
  const TodayFunction();

  @override
  String get name => 'Aujourdhui';

  @override
  List<String> get aliases => const ['TODAY'];

  @override
  String get example => 'Aujourdhui()';

  @override
  String get description =>
      'Donne la date du jour : Échéance - Aujourdhui() donne le temps '
      'restant.';

  @override
  FormulaUnit get unit => FormulaUnit.date;

  @override
  double? compute(DateTime now) =>
      _inDays(DateTime.utc(now.year, now.month, now.day));
}

/// Kept to the minute, as the sheet is computed again every minute for it.
final class NowFunction extends ValueFunction {
  const NowFunction();

  @override
  String get name => 'Maintenant';

  @override
  List<String> get aliases => const ['NOW'];

  @override
  String get example => 'Maintenant()';

  @override
  String get description =>
      'Donne la date et l\'heure, à la minute ; le résultat se met à jour '
      'chaque minute.';

  @override
  FormulaUnit get unit => FormulaUnit.date;

  @override
  bool get readsTheTimeOfDay => true;

  @override
  double? compute(DateTime now) =>
      _inDays(DateTime.utc(now.year, now.month, now.day, now.hour, now.minute));
}

/// Reads one part of a date, or of a moment: the day, the hour…
abstract base class _DatePartFunction extends RowFunction {
  const _DatePartFunction();

  @override
  FormulaParameterInfo get valueParameter => _date;

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  int part(DateTime moment);

  @override
  double? compute(double value, List<double> parameters) =>
      part(_moment(value)).toDouble();
}

/// [days] as the engine counts them (see [FormulaUnit.date]), to the
/// millisecond.
DateTime _moment(double days) => DateTime.fromMillisecondsSinceEpoch(
  (days * Duration.millisecondsPerDay).round(),
  isUtc: true,
);

double _inDays(DateTime moment) =>
    moment.millisecondsSinceEpoch / Duration.millisecondsPerDay;

/// [day] is in that month.
DateTime _lastDayOfMonth(DateTime day) =>
    DateTime.utc(day.year, day.month + 1, 0);

bool _isWorkingDay(DateTime day) =>
    day.weekday != DateTime.saturday && day.weekday != DateTime.sunday;
