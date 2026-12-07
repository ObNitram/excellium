import 'package:excellium_core/excellium_core.dart';

import '../grid/cell_format.dart';
import '../grid/column_type_ui.dart';

String severityLabel(ConstraintSeverity severity) => switch (severity) {
  ConstraintSeverity.warning => 'Avertissement',
  ConstraintSeverity.error => 'Erreur',
};

/// Why a value was refused when it was entered: shown under the edit bar.
String constraintRefusalText(ConstraintViolation violation) {
  final column = '« ${columnTitle(violation.column)} »';
  final noun = _valueNoun(violation.column.type);
  return switch (violation.kind) {
    ConstraintKind.notEmpty =>
      'La colonne $column est obligatoire : la cellule ne peut pas être vidée.',
    ConstraintKind.unique =>
      'La colonne $column n\'accepte pas de doublon : la ligne '
          '${_rowNumber(violation)} contient déjà cette valeur.',
    ConstraintKind.minimum || ConstraintKind.maximum =>
      'La colonne $column n\'accepte pas de $noun ${_comparison(violation)} '
          '${_boundText(violation)}.',
  };
}

/// What is wrong with a cell, for its tooltip: one line per broken constraint,
/// starting with its severity.
String cellViolationsText(List<ConstraintViolation> violations) => [
  for (final violation in violations)
    '${severityLabel(violation.severity)} : ${_problem(violation)}',
].join('\n');

String _problem(ConstraintViolation violation) {
  final noun = _valueNoun(violation.column.type);
  final adjective = _adjective(violation);
  return switch (violation.kind) {
    ConstraintKind.notEmpty => 'cellule obligatoire, à remplir.',
    ConstraintKind.unique =>
      'doublon, la ligne ${_rowNumber(violation)} contient la même valeur.',
    ConstraintKind.minimum =>
      '$noun $adjective au minimum, ${_boundText(violation)}.',
    ConstraintKind.maximum =>
      '$noun $adjective au maximum, ${_boundText(violation)}.',
  };
}

String _valueNoun(ColumnType type) => switch (type) {
  ColumnType.date => 'date',
  ColumnType.duration => 'durée',
  _ => 'valeur',
};

String _adjective(ConstraintViolation violation) => switch ((
  violation.column.type == ColumnType.date,
  violation.kind == ConstraintKind.minimum,
)) {
  (true, true) => 'antérieure',
  (true, false) => 'postérieure',
  (false, true) => 'inférieure',
  (false, false) => 'supérieure',
};

/// "inférieure à", "postérieure au" before a fixed date, "antérieure à" before
/// a computed one.
String _comparison(ConstraintViolation violation) {
  final beforeFixedDate =
      violation.column.type == ColumnType.date &&
      violation.boundFormula == null;
  return '${_adjective(violation)} ${beforeFixedDate ? 'au' : 'à'}';
}

/// "0", "01/01/2026", "=Budget × 1,1, ici 1 320", "=Début, ici le
/// 04/12/2026".
String _boundText(ConstraintViolation violation) {
  final value = formatCell(
    violation.bound,
    violation.column.type,
    quantityUnit: violation.column.quantityUnit,
  );
  final formula = violation.boundFormula;
  if (formula == null) return value;
  final article = violation.column.type == ColumnType.date ? 'le ' : '';
  return '$calcPrefix$formula, ici $article$value';
}

int _rowNumber(ConstraintViolation violation) =>
    (violation.rowWithSameValue?.position ?? 0) + 1;
