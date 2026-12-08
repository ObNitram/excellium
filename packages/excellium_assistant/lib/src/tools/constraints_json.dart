import 'package:excellium_core/excellium_core.dart';

/// `{"not_empty": "error", "unique": "warning", "conditions": [{"formula":
/// "Fin >= Début", "severity": "error", "message": "…"}]}`; empty without any
/// constraint.
Map<String, Object?> constraintsToJson(ColumnDef column) {
  final constraints = column.constraints;
  return {
    if (constraints.notEmpty case final severity?) 'not_empty': severity.name,
    if (constraints.unique case final severity?) 'unique': severity.name,
    if (constraints.conditions.isNotEmpty)
      'conditions': [
        for (final condition in constraints.conditions)
          {
            'formula': condition.formula,
            'severity': condition.severity.name,
            if (condition.message.isNotEmpty) 'message': condition.message,
          },
      ],
  };
}

/// Why a write was refused, for the model. Row numbers are those `read_rows`
/// gives.
String constraintRefusalMessage(ConstraintViolation violation) {
  final name = '"${violation.column.label}"';
  return switch (violation.kind) {
    ConstraintKind.notEmpty =>
      'Column $name has an error-level not_empty constraint: its cell cannot '
          'be left empty in a row that holds other values.',
    ConstraintKind.unique =>
      'Column $name has an error-level unique constraint: row '
          '${violation.rowWithSameValue!.position + 1} already holds this '
          'value.',
    ConstraintKind.condition =>
      'Column $name has an error-level condition, the formula '
          '"${violation.condition!.formula}", which is false for this row'
          '${_explained(violation.condition!.message)}.',
  };
}

String _explained(String message) =>
    message.isEmpty ? '' : ' (the user explains it: "$message")';
