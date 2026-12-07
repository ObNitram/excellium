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
  final bound = _bound(violation);
  final isDate = violation.column.type == ColumnType.date;
  return switch (violation.kind) {
    ConstraintKind.notEmpty =>
      'La colonne $column est obligatoire : la cellule ne peut pas être vidée.',
    ConstraintKind.unique =>
      'La colonne $column n\'accepte pas de doublon : la ligne '
          '${_rowNumber(violation)} contient déjà cette valeur.',
    ConstraintKind.minimum =>
      'La colonne $column n\'accepte pas de $noun '
          '${isDate ? 'antérieure au' : 'inférieure à'} $bound.',
    ConstraintKind.maximum =>
      'La colonne $column n\'accepte pas de $noun '
          '${isDate ? 'postérieure au' : 'supérieure à'} $bound.',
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
  final bound = _bound(violation);
  final isDate = violation.column.type == ColumnType.date;
  return switch (violation.kind) {
    ConstraintKind.notEmpty => 'cellule obligatoire, à remplir.',
    ConstraintKind.unique =>
      'doublon, la ligne ${_rowNumber(violation)} contient la même valeur.',
    ConstraintKind.minimum =>
      '$noun ${isDate ? 'antérieure' : 'inférieure'} au minimum, $bound.',
    ConstraintKind.maximum =>
      '$noun ${isDate ? 'postérieure' : 'supérieure'} au maximum, $bound.',
  };
}

String _valueNoun(ColumnType type) => switch (type) {
  ColumnType.date => 'date',
  ColumnType.duration => 'durée',
  _ => 'valeur',
};

int _rowNumber(ConstraintViolation violation) =>
    (violation.rowWithSameValue?.position ?? 0) + 1;

String _bound(ConstraintViolation violation) => formatCell(
  violation.bound,
  violation.column.type,
  quantityUnit: violation.column.quantityUnit,
);
