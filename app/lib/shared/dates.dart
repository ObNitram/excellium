/// Noms français des mois et des jours, pour l'affichage Calendrier et le
/// calendrier déroulant.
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

/// Noms abrégés des mois, en minuscules comme dans une phrase.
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

/// Les jours, la semaine commençant le lundi.
const weekdayNames = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// « Décembre 2026 ».
String monthLabel(DateTime month) =>
    '${monthNames[month.month - 1]} ${month.year}';

/// « vendredi 4 décembre 2026 ».
String longDate(DateTime day) =>
    '${weekdayNames[day.weekday - 1]} ${day.day} '
    '${monthNames[day.month - 1].toLowerCase()} ${day.year}';
