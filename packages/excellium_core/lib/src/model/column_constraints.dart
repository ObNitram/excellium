import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'column.dart';

/// A warning lets the value in and points it out; an error refuses it when it
/// is entered.
enum ConstraintSeverity { warning, error }

/// A formula that must be true, row by row, for the value of the column to be
/// accepted: `Fin >= Début` on the column Fin, `Prix >= 0` on the column Prix.
@immutable
final class ConstraintCondition {
  /// [formula] is written like that of a Formula column, without the leading
  /// `=`, and gives true or false: a comparison (`Budget <= Plafond`), a
  /// Boolean column, or conditions combined (`Et(…)`, `Ou(…)`, `Non(…)`). An
  /// empty cell is not checked, nor a row for which the formula gives nothing
  /// (`Si` without a third value). A cited cell that is empty is read as in
  /// any formula: it equals only an empty cell, and `<`, `<=`, `>`, `>=` with
  /// it are false; `Estvide` tests it.
  const ConstraintCondition(this.formula, this.severity, {this.message = ''});

  final String formula;
  final ConstraintSeverity severity;

  /// Written by the user to explain the rule, shown instead of the formula.
  /// Empty when there is none.
  final String message;

  ConstraintCondition withSeverity(ConstraintSeverity severity) =>
      ConstraintCondition(formula, severity, message: message);

  @override
  bool operator ==(Object other) =>
      other is ConstraintCondition &&
      other.formula == formula &&
      other.severity == severity &&
      other.message == message;

  @override
  int get hashCode => Object.hash(formula, severity, message);

  @override
  String toString() =>
      'ConstraintCondition(=$formula, ${severity.name}'
      '${message.isEmpty ? '' : ', "$message"'})';
}

/// What the values of a column must respect. A `null` constraint is off.
///
/// A column that changes type keeps its constraints; a unique constraint waits
/// for it to take back a type that accepts it, like the unit of a Quantity
/// column. Conditions read their own columns, whatever the type.
@immutable
final class ColumnConstraints {
  const ColumnConstraints({
    this.notEmpty,
    this.unique,
    this.conditions = const [],
  });

  static const none = ColumnConstraints();

  /// The cell cannot stay empty, unless its whole row is: a row without any
  /// value is not filled in yet.
  final ConstraintSeverity? notEmpty;

  /// No two rows hold the same value. Texts that differ only by their capitals
  /// are the same value.
  final ConstraintSeverity? unique;

  /// In the order they were added, which is the order of their messages.
  final List<ConstraintCondition> conditions;

  bool get isEmpty => notEmpty == null && unique == null && conditions.isEmpty;

  int get count =>
      (notEmpty == null ? 0 : 1) + (unique == null ? 0 : 1) + conditions.length;

  ColumnConstraints withNotEmpty(ConstraintSeverity? severity) =>
      ColumnConstraints(
        notEmpty: severity,
        unique: unique,
        conditions: conditions,
      );

  ColumnConstraints withUnique(ConstraintSeverity? severity) =>
      ColumnConstraints(
        notEmpty: notEmpty,
        unique: severity,
        conditions: conditions,
      );

  ColumnConstraints withConditions(List<ConstraintCondition> conditions) =>
      ColumnConstraints(
        notEmpty: notEmpty,
        unique: unique,
        conditions: List.unmodifiable(conditions),
      );

  /// With the formulas of the conditions rewritten by [rewrite]: when a column
  /// they cite is renamed.
  ColumnConstraints withFormulasRewritten(
    String Function(String formula) rewrite,
  ) => withConditions([
    for (final condition in conditions)
      ConstraintCondition(
        rewrite(condition.formula),
        condition.severity,
        message: condition.message,
      ),
  ]);

  @override
  bool operator ==(Object other) =>
      other is ColumnConstraints &&
      other.notEmpty == notEmpty &&
      other.unique == unique &&
      const ListEquality<ConstraintCondition>().equals(
        other.conditions,
        conditions,
      );

  @override
  int get hashCode => Object.hash(notEmpty, unique, Object.hashAll(conditions));

  @override
  String toString() =>
      'ColumnConstraints(notEmpty: $notEmpty, unique: $unique, '
      'conditions: $conditions)';
}

/// Which constraints a column of this type can have. A Formula column has
/// none: its values are computed, never entered.
extension ConstraintsOfColumnType on ColumnType {
  bool get acceptsConstraints => this != ColumnType.formula;

  /// Two booleans out of three would always be the same.
  bool get acceptsUniqueConstraint =>
      acceptsConstraints && this != ColumnType.boolean;
}
