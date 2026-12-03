/// French names, for the Calendar layout and the dropdown calendar.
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
String weekLabel(DateTime monday) {
  final sunday = monday.add(const Duration(days: 6));
  if (monday.month == sunday.month) {
    return '${monday.day} – ${sunday.day} '
        '${monthNames[sunday.month - 1].toLowerCase()} ${sunday.year}';
  }
  final first = '${monday.day} ${shortMonthNames[monday.month - 1]}';
  final last =
      '${sunday.day} ${shortMonthNames[sunday.month - 1]} ${sunday.year}';
  return monday.year == sunday.year
      ? '$first – $last'
      : '$first ${monday.year} – $last';
}
