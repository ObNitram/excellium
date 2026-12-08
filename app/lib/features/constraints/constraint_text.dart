import 'package:excellium_core/excellium_core.dart';

import '../grid/column_type_ui.dart';

String severityLabel(ConstraintSeverity severity) => switch (severity) {
  ConstraintSeverity.warning => 'Avertissement',
  ConstraintSeverity.error => 'Erreur',
};

/// Why a value was refused when it was entered: shown under the edit bar.
String constraintRefusalText(ConstraintViolation violation) {
  final column = '« ${columnTitle(violation.column)} »';
  return switch (violation.kind) {
    ConstraintKind.notEmpty =>
      'La colonne $column est obligatoire : la cellule ne peut pas être vidée.',
    ConstraintKind.unique =>
      'La colonne $column n\'accepte pas de doublon : la ligne '
          '${_rowNumber(violation)} contient déjà cette valeur.',
    // The message of the user explains the rule better than its formula.
    ConstraintKind.condition => switch (violation.condition!) {
      ConstraintCondition(:final message) when message.isNotEmpty => message,
      ConstraintCondition(:final formula) =>
        'La colonne $column n\'accepte que des '
            '${_valuesNoun(violation.column.type)} qui vérifient '
            '$calcPrefix$formula.',
    },
  };
}

/// What is wrong with a cell, for its tooltip: one line per broken constraint,
/// starting with its severity.
String cellViolationsText(List<ConstraintViolation> violations) => [
  for (final violation in violations)
    '${severityLabel(violation.severity)} : ${_problem(violation)}',
].join('\n');

String _problem(ConstraintViolation violation) => switch (violation.kind) {
  ConstraintKind.notEmpty => 'cellule obligatoire, à remplir.',
  ConstraintKind.unique =>
    'doublon, la ligne ${_rowNumber(violation)} contient la même valeur.',
  ConstraintKind.condition => switch (violation.condition!) {
    ConstraintCondition(:final message) when message.isNotEmpty => message,
    ConstraintCondition(:final formula) =>
      'condition non vérifiée, $calcPrefix$formula.',
  },
};

String _valuesNoun(ColumnType type) => switch (type) {
  ColumnType.date => 'dates',
  ColumnType.duration => 'durées',
  _ => 'valeurs',
};

int _rowNumber(ConstraintViolation violation) =>
    (violation.rowWithSameValue?.position ?? 0) + 1;
