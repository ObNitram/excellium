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
