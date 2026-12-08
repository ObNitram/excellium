import '../model/column_constraints.dart';

/// The constraints of a column as JSON, the same in the workbook file and in
/// the database: `{"notEmpty": "error", "unique": "warning", "conditions":
/// [{"formula": "Fin >= Début", "severity": "error", "message": "La fin suit
/// le début."}]}`. Empty without any constraint.
Map<String, Object?> columnConstraintsToJson(ColumnConstraints constraints) => {
  if (constraints.notEmpty case final severity?) 'notEmpty': severity.name,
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

/// A constraint that does not read is left out, and so are the minimum and
/// the maximum written by earlier versions, which conditions replace.
ColumnConstraints columnConstraintsFromJson(Object? json) {
  if (json is! Map<String, Object?>) return ColumnConstraints.none;
  ConstraintSeverity? severity(Object? name) =>
      ConstraintSeverity.values.asNameMap()[name];
  ConstraintCondition? condition(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final level = severity(json['severity']);
    final formula = json['formula'];
    if (level == null || formula is! String || formula.trim().isEmpty) {
      return null;
    }
    final message = json['message'];
    return ConstraintCondition(
      formula,
      level,
      message: message is String ? message.trim() : '',
    );
  }

  final conditions = json['conditions'];
  return ColumnConstraints(
    notEmpty: severity(json['notEmpty']),
    unique: severity(json['unique']),
    conditions: [
      if (conditions is List<Object?>)
        for (final encoded in conditions) ?condition(encoded),
    ],
  );
}
