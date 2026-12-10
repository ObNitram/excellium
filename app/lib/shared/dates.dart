/// French names and labels of dates.
library;

const monthNames = [
  'Janvier',
  'Février',
  'Mars',
  'Avril',
  'Mai',
  'Juin',
  'Juillet',
  'Août',
  'Septembre',
  'Octobre',
  'Novembre',
  'Décembre',
];

/// In lowercase, as within a sentence.
const shortMonthNames = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

/// The week starts on Monday.
const weekdayNames = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// "Décembre 2026"
String monthLabel(DateTime month) =>
    '${monthNames[month.month - 1]} ${month.year}';

/// "vendredi 4 décembre 2026"
String longDate(DateTime day) =>
    '${weekdayNames[day.weekday - 1]} ${day.day} '
    '${monthNames[day.month - 1].toLowerCase()} ${day.year}';

/// "1 – 7 décembre 2026", "30 nov. – 6 déc. 2026" or "29 déc. 2025 – 4 janv.
/// 2026", for the week that starts on [monday].
String weekLabel(DateTime monday) =>
    periodLabel(monday, monday.add(const Duration(days: 6)));

/// From [first] to [last] included, with the month and the year written once
/// when they do not change.
String periodLabel(DateTime first, DateTime last) {
  if (first.year == last.year && first.month == last.month) {
    return '${first.day} – ${last.day} '
        '${monthNames[last.month - 1].toLowerCase()} ${last.year}';
  }
  final from = '${first.day} ${shortMonthNames[first.month - 1]}';
  final to = '${last.day} ${shortMonthNames[last.month - 1]} ${last.year}';
  return first.year == last.year ? '$from – $to' : '$from ${first.year} – $to';
}

/// "4 déc." for a day of [year], "4 déc. 2027" for a day of another year.
String shortDate(DateTime day, {required int year}) =>
    '${day.day} ${shortMonthNames[day.month - 1]}'
    '${day.year == year ? '' : ' ${day.year}'}';

/// "14:05", "9:30"
String shortTime(DateTime at) =>
    '${at.hour}:${at.minute.toString().padLeft(2, '0')}';

/// "Aujourd'hui, 14:05", "Hier, 9:30", "28 nov.", "3 déc. 2025": when a
/// conversation or a workbook was last used.
String recentDateLabel(DateTime at, {required DateTime now}) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final time = shortTime(at);
  if (day == today) return 'Aujourd\'hui, $time';
  if (day == DateTime(now.year, now.month, now.day - 1)) return 'Hier, $time';
  final dayAndMonth = '${at.day} ${shortMonthNames[at.month - 1]}';
  return at.year == now.year ? dayAndMonth : '$dayAndMonth ${at.year}';
}
