import 'package:meta/meta.dart';

import 'cell_value.dart';
import 'column.dart';
import 'quantity_unit.dart';

/// A warning lets the value in and points it out; an error refuses it when it
/// is entered.
enum ConstraintSeverity { warning, error }

/// A minimum or a maximum, in the type of its column: a number for a Number,
/// Percent or Quantity column (in the unit of the column), a date, a duration.
@immutable
final class ConstraintBound {
  const ConstraintBound(this.value, this.severity);

  final CellValue value;
  final ConstraintSeverity severity;

  @override
  bool operator ==(Object other) =>
      other is ConstraintBound &&
      other.value == value &&
      other.severity == severity;

  @override
  int get hashCode => Object.hash(value, severity);

  @override
  String toString() => 'ConstraintBound($value, ${severity.name})';
}

/// What the values of a column must respect. A `null` constraint is off.
///
/// A column that changes type keeps the constraints its new type accepts; the
/// others wait for it to take back a type that accepts them, like the unit of a
/// Quantity column.
@immutable
final class ColumnConstraints {
  const ColumnConstraints({
    this.notEmpty,
    this.unique,
    this.minimum,
    this.maximum,
  });

  static const none = ColumnConstraints();

  /// The cell cannot stay empty, unless its whole row is: a row without any
  /// value is not filled in yet.
  final ConstraintSeverity? notEmpty;

  /// No two rows hold the same value. Texts that differ only by their capitals
  /// are the same value.
  final ConstraintSeverity? unique;

  final ConstraintBound? minimum;
  final ConstraintBound? maximum;

  bool get isEmpty =>
      notEmpty == null && unique == null && minimum == null && maximum == null;

  int get count => [
    notEmpty,
    unique,
    minimum,
    maximum,
  ].where((constraint) => constraint != null).length;

  ColumnConstraints withNotEmpty(ConstraintSeverity? severity) =>
      ColumnConstraints(
        notEmpty: severity,
        unique: unique,
        minimum: minimum,
        maximum: maximum,
      );

  ColumnConstraints withUnique(ConstraintSeverity? severity) =>
      ColumnConstraints(
        notEmpty: notEmpty,
        unique: severity,
        minimum: minimum,
        maximum: maximum,
      );

  ColumnConstraints withMinimum(ConstraintBound? bound) => ColumnConstraints(
    notEmpty: notEmpty,
    unique: unique,
    minimum: bound,
    maximum: maximum,
  );

  ColumnConstraints withMaximum(ConstraintBound? bound) => ColumnConstraints(
    notEmpty: notEmpty,
    unique: unique,
    minimum: minimum,
    maximum: bound,
  );

  /// Bounds that make no sense in [type] (a number in a Date column) are
  /// dropped; the other constraints stay.
  ColumnConstraints keptOnBecoming(ColumnType type) => ColumnConstraints(
    notEmpty: notEmpty,
    unique: unique,
    minimum: _boundFitting(minimum, type),
    maximum: _boundFitting(maximum, type),
  );

  static ConstraintBound? _boundFitting(
    ConstraintBound? bound,
    ColumnType type,
  ) => bound != null && type.acceptsBoundConstraints && bound.value.fits(type)
      ? bound
      : null;

  /// For a Quantity column whose numbers are converted from [from] to [to].
  ColumnConstraints withBoundsConverted(QuantityUnit from, QuantityUnit to) {
    ConstraintBound? converted(ConstraintBound? bound) => switch (bound) {
      ConstraintBound(value: NumberValue(:final number), :final severity) =>
        ConstraintBound(NumberValue(from.convert(number, to)), severity),
      _ => bound,
    };
    return ColumnConstraints(
      notEmpty: notEmpty,
      unique: unique,
      minimum: converted(minimum),
      maximum: converted(maximum),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ColumnConstraints &&
      other.notEmpty == notEmpty &&
      other.unique == unique &&
      other.minimum == minimum &&
      other.maximum == maximum;

  @override
  int get hashCode => Object.hash(notEmpty, unique, minimum, maximum);

  @override
  String toString() =>
      'ColumnConstraints(notEmpty: $notEmpty, unique: $unique, '
      'minimum: $minimum, maximum: $maximum)';
}

/// Which constraints a column of this type can have. A Formula column has
/// none: its values are computed, never entered.
extension ConstraintsOfColumnType on ColumnType {
  bool get acceptsConstraints => this != ColumnType.formula;

  /// Two booleans out of three would always be the same.
  bool get acceptsUniqueConstraint =>
      acceptsConstraints && this != ColumnType.boolean;

  /// Types whose values are ordered.
  bool get acceptsBoundConstraints => switch (this) {
    ColumnType.number ||
    ColumnType.percent ||
    ColumnType.quantity ||
    ColumnType.date ||
    ColumnType.duration => true,
    _ => false,
  };
}
