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
    ConstraintKind.condition =>
      _messageOf(violation) ??
          'La colonne $column n\'accepte que des '
              '${_valuesNoun(violation.column.type)} qui vérifient '
              '$calcPrefix${violation.condition!.formula}.',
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
  ConstraintKind.condition =>
    _messageOf(violation) ??
        'condition non vérifiée, $calcPrefix${violation.condition!.formula}.',
};

/// What the user wrote to explain the condition: it says more than its
/// formula. `null` when there is none.
String? _messageOf(ConstraintViolation violation) =>
    switch (violation.condition?.message) {
      final message? when message.isNotEmpty => message,
      _ => null,
    };

String _valuesNoun(ColumnType type) => switch (type) {
  ColumnType.date => 'dates',
  ColumnType.duration => 'durées',
  _ => 'valeurs',
};

int _rowNumber(ConstraintViolation violation) =>
    (violation.rowWithSameValue?.position ?? 0) + 1;
