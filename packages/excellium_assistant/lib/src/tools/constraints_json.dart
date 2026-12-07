import 'package:excellium_core/excellium_core.dart';

import 'cell_json.dart';

/// `{"not_empty": "error", "minimum": {"value": 0, "severity": "warning"},
/// "maximum": {"formula": "Budget", "severity": "error"}}`; empty without any
/// constraint.
Map<String, Object?> constraintsToJson(ColumnDef column) {
  final constraints = column.constraints;
  Map<String, Object?> bound(ConstraintBound bound) => {
    if (bound.formula case final formula?)
      'formula': formula
    else
      'value': cellValueToJson(bound.value, column.type),
    'severity': bound.severity.name,
  };
  return {
    if (constraints.notEmpty case final severity?) 'not_empty': severity.name,
    if (constraints.unique case final severity?) 'unique': severity.name,
    if (constraints.minimum case final minimum?) 'minimum': bound(minimum),
    if (constraints.maximum case final maximum?) 'maximum': bound(maximum),
  };
}

/// Why a write was refused, for the model. Row numbers are those `read_rows`
/// gives.
String constraintRefusalMessage(ConstraintViolation violation) {
  final column = violation.column;
  final name = '"${column.label}"';
  final computedBy = switch (violation.boundFormula) {
    final formula? => ', computed by the formula "$formula" for this row',
    null => '',
  };
  Object? bound() => cellValueToJson(violation.bound, column.type);
  return switch (violation.kind) {
    ConstraintKind.notEmpty =>
      'Column $name has an error-level not_empty constraint: its cell cannot '
          'be left empty in a row that holds other values.',
    ConstraintKind.unique =>
      'Column $name has an error-level unique constraint: row '
          '${violation.rowWithSameValue!.position + 1} already holds this '
          'value.',
    ConstraintKind.minimum =>
      'Column $name has an error-level minimum of ${jsonEncodable(bound()!)}'
          '$computedBy: smaller values are refused.',
    ConstraintKind.maximum =>
      'Column $name has an error-level maximum of ${jsonEncodable(bound()!)}'
          '$computedBy: larger values are refused.',
  };
}
