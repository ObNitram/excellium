import 'package:excellium_core/excellium_core.dart';

import '../grid/cell_format.dart';

/// Shown in a cell whose formula is rejected.
const String formulaErrorMark = '#ERREUR';

String formulaErrorMessage(FormulaError error) {
  final detail = error.detail;
  return switch (error.code) {
    FormulaErrorCode.unexpectedCharacter =>
      'Caractère inattendu : « $detail ».',
    FormulaErrorCode.missingBracket => 'Il manque un crochet fermant « ] ».',
    FormulaErrorCode.missingParenthesis => 'Il manque une parenthèse fermante.',
    FormulaErrorCode.incomplete => 'La formule est incomplète.',
    FormulaErrorCode.unexpectedToken => 'Élément inattendu : « $detail ».',
    FormulaErrorCode.strayArgumentSeparator =>
      'Le point-virgule sépare des colonnes dans une fonction, par exemple '
          'Somme(A; B).',
    FormulaErrorCode.unknownColumn => 'Colonne inconnue : « $detail ».',
    FormulaErrorCode.unknownFunction => 'Fonction inconnue : « $detail ».',
    FormulaErrorCode.wrongArgumentCount =>
      'La fonction $detail n\'a pas le bon nombre d\'éléments.',
    FormulaErrorCode.notNumeric =>
      '« $detail » n\'est pas une colonne numérique : comptez-la avec '
          'Nombre($detail), ou écrivez-la dans un texte avec &.',
    FormulaErrorCode.textNotComputable =>
      'Le texte $detail n\'entre pas dans un calcul : comparez-le, joignez-le '
          'avec &, ou lisez-y un nombre avec Cnum.',
    FormulaErrorCode.notText =>
      '« $detail » n\'est liée à aucune feuille : comptez ses cases avec '
          'Nombre($detail).',
    FormulaErrorCode.invalidPattern =>
      'L\'expression régulière donnée à $detail ne se lit pas.',
    FormulaErrorCode.notAReference =>
      '« $detail » n\'est pas une colonne Référence liée à une feuille : '
          'aucun point ne peut la suivre.',
    FormulaErrorCode.unknownLinkedColumn =>
      'La feuille liée n\'a pas de colonne « $detail ».',
    FormulaErrorCode.sheetNotLinked =>
      'La feuille « $detail » n\'a pas de colonne Référence vers celle-ci.',
    FormulaErrorCode.ambiguousLink =>
      'La feuille « $detail » pointe vers celle-ci par plusieurs colonnes '
          'Référence : écrivez juste après « $detail. » celle à suivre.',
    FormulaErrorCode.listNeedsSummary =>
      '« $detail » donne plusieurs valeurs par ligne : résumez-les, par '
          'exemple avec Somme($detail) ou Nombre($detail).',
    FormulaErrorCode.missingQuote =>
      'Il manque le guillemet qui ferme le texte.',
    FormulaErrorCode.notComparable =>
      'Ces deux valeurs ne se comparent pas : un texte se compare à un texte, '
          'une date à une date, un nombre à un nombre ou à une durée.',
    FormulaErrorCode.conditionExpected =>
      'La fonction $detail attend une condition, par exemple Statut = "Fait" '
          'ou une colonne Booléen.',
    FormulaErrorCode.mixedNatures =>
      'La fonction $detail reçoit des valeurs de natures différentes : '
          'donnez-lui des nombres, des pourcentages, des dates ou des durées, '
          'sans les mélanger.',
    FormulaErrorCode.datesNotComputable =>
      'Ce calcul n\'a pas de sens sur des dates : une date reçoit ou perd des '
          'jours, ou se soustrait d\'une autre date.',
    FormulaErrorCode.dateExpected =>
      'La fonction $detail attend une date, par exemple une colonne Date ou '
          'Aujourdhui().',
    FormulaErrorCode.eventExpected =>
      'La fonction $detail attend une colonne Événement.',
    FormulaErrorCode.cyclic => 'Une formule ne peut pas dépendre d\'elle-même.',
    FormulaErrorCode.brokenColumn =>
      'La colonne « $detail » contient une erreur.',
  };
}

/// "–" when there is nothing to compute. A duration follows
/// [durationDisplay].
String formulaValueText(
  double? value,
  FormulaUnit unit, {
  DurationDisplay durationDisplay = DurationDisplay.automatic,
}) {
  final cell = formulaAsCell(value, unit);
  return cell == null
      ? '–'
      : formatCell(cell.value, cell.type, durationDisplay: durationDisplay);
}

typedef CalcDisplay = ({
  String text,

  /// A calculation result is shown in bold.
  bool isValue,

  /// A single number is right-aligned, as in the table.
  bool isNumber,

  /// Only set when the calculation is rejected.
  FormulaError? error,
});

CalcDisplay calcDisplay(CalcCell cell) {
  switch (cell) {
    case CalcBlank():
      return (text: '', isValue: false, isNumber: false, error: null);
    case CalcText(:final text):
      return (text: text, isValue: false, isNumber: false, error: null);
    case CalcResult(:final outcome):
      switch (outcome) {
        case FormulaFailure(:final error):
          return (
            text: formulaErrorMark,
            isValue: false,
            isNumber: false,
            error: error,
          );
        case FormulaScalar(:final value, :final unit):
          return (
            text: formulaValueText(value, unit),
            isValue: true,
            isNumber: true,
            error: null,
          );
        case FormulaTextScalar(:final text):
          return (
            text: text ?? '–',
            isValue: true,
            isNumber: false,
            error: null,
          );
        case FormulaColumn(:final values, :final unit):
          return (
            text: _someValues([
              for (final value in values.nonNulls)
                formulaValueText(value, unit),
            ]),
            isValue: true,
            isNumber: false,
            error: null,
          );
        case FormulaTextColumn(:final texts):
          return (
            text: _someValues(texts.nonNulls.toList()),
            isValue: true,
            isNumber: false,
            error: null,
          );
        case FormulaEmpty():
          return (text: '', isValue: false, isNumber: false, error: null);
      }
  }
}

/// `3 valeurs : 1200 · 850 · 600`, the first four only.
String _someValues(List<String> shown) {
  if (shown.isEmpty) return 'Aucune valeur';
  return '${shown.length} ${shown.length > 1 ? 'valeurs' : 'valeur'} : '
      '${shown.take(4).join(' · ')}${shown.length > 4 ? ' …' : ''}';
}

/// The column as written in a formula: its name, in brackets if it contains
/// anything else than letters and digits, or its letter if it has no name.
String formulaReference(ColumnDef column) {
  final name = column.name.trim();
  if (name.isEmpty) return column.letter;
  final simple = RegExp(r'^[A-Za-zÀ-ÖØ-öø-ÿ_][A-Za-zÀ-ÖØ-öø-ÿ0-9_]*$');
  return simple.hasMatch(name) ? name : '[$name]';
}
