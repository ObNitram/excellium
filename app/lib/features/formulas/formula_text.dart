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
      '« $detail » n\'est pas une colonne numérique. Essayez Nombre($detail).',
    FormulaErrorCode.datesNotComputable =>
      'Ce calcul n\'a pas de sens sur des dates : une date reçoit ou perd des '
          'jours, ou se soustrait d\'une autre date.',
    FormulaErrorCode.dateExpected =>
      'La fonction $detail attend une date, par exemple une colonne Date ou '
          'Aujourdhui().',
    FormulaErrorCode.eventExpected =>
      'La fonction $detail attend une colonne Événement.',
    FormulaErrorCode.multipleNotCombinable =>
      'Une fonction appliquée à plusieurs colonnes donne plusieurs '
          'résultats : gardez une seule colonne ici.',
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
        case FormulaMultiple(:final parts):
          return (
            text: [
              for (final part in parts)
                '${part.label} ${formulaValueText(part.value, part.unit)}',
            ].join(' · '),
            isValue: true,
            isNumber: false,
            error: null,
          );
        case FormulaColumn(:final values, :final unit):
          final present = values.nonNulls.toList();
          final head = present
              .take(4)
              .map((value) => formulaValueText(value, unit))
              .join(' · ');
          return (
            text: present.isEmpty
                ? 'Aucune valeur'
                : '${present.length} '
                      '${present.length > 1 ? 'valeurs' : 'valeur'} : $head'
                      '${present.length > 4 ? ' …' : ''}',
            isValue: true,
            isNumber: false,
            error: null,
          );
        case FormulaEmpty():
          return (text: '', isValue: false, isNumber: false, error: null);
      }
  }
}

/// The column as written in a formula: its name, in brackets if it contains
/// anything else than letters and digits, or its letter if it has no name.
String formulaReference(ColumnDef column) {
  final name = column.name.trim();
  if (name.isEmpty) return column.letter;
  final simple = RegExp(r'^[A-Za-zÀ-ÖØ-öø-ÿ_][A-Za-zÀ-ÖØ-öø-ÿ0-9_]*$');
  return simple.hasMatch(name) ? name : '[$name]';
}
