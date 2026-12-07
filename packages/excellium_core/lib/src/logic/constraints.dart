import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/column_constraints.dart';
import '../model/ids.dart';
import '../model/row.dart';
import 'cell_input.dart';

enum ConstraintKind { notEmpty, unique, minimum, maximum }

/// A cell that breaks a constraint of its column.
@immutable
final class ConstraintViolation {
  const ConstraintViolation({
    required this.column,
    required this.kind,
    required this.severity,
    this.bound,
    this.rowWithSameValue,
  });

  final ColumnDef column;
  final ConstraintKind kind;
  final ConstraintSeverity severity;

  /// The minimum or the maximum that is crossed.
  final CellValue? bound;

  /// For [ConstraintKind.unique]: the first other row that holds the value.
  final SheetRow? rowWithSameValue;

  @override
  bool operator ==(Object other) =>
      other is ConstraintViolation &&
      other.column.id == column.id &&
      other.kind == kind &&
      other.severity == severity &&
      other.bound == bound &&
      other.rowWithSameValue?.id == rowWithSameValue?.id &&
      other.rowWithSameValue?.position == rowWithSameValue?.position;

  @override
  int get hashCode => Object.hash(
    column.id,
    kind,
    severity,
    bound,
    rowWithSameValue?.id,
    rowWithSameValue?.position,
  );

  @override
  String toString() =>
      'ConstraintViolation(${column.label}, ${kind.name}, ${severity.name})';
}

/// Why a value typed or picked for a cell was not written.
@immutable
sealed class CellEntryRefusal {
  const CellEntryRefusal();
}

/// The text does not read as a value of the type of the column.
final class UnreadableCellInput extends CellEntryRefusal {
  const UnreadableCellInput(this.error);

  final CellInputError error;

  @override
  bool operator ==(Object other) =>
      other is UnreadableCellInput && other.error == error;

  @override
  int get hashCode => error.hashCode;

  @override
  String toString() => 'UnreadableCellInput(${error.name})';
}

/// The value breaks an error-level constraint of the column.
final class RefusedByConstraint extends CellEntryRefusal {
  const RefusedByConstraint(this.violation);

  final ConstraintViolation violation;

  @override
  bool operator ==(Object other) =>
      other is RefusedByConstraint && other.violation == violation;

  @override
  int get hashCode => violation.hashCode;

  @override
  String toString() => 'RefusedByConstraint($violation)';
}

/// Thrown by the writes of `WorkbookService` that would break an error-level
/// constraint. Nothing is written.
final class ConstraintRefusalException implements Exception {
  const ConstraintRefusalException(this.row, this.violation);

  /// The row as it would have been: a row added by the write has no place in
  /// the sheet.
  final SheetRow row;
  final ConstraintViolation violation;

  @override
  String toString() => 'ConstraintRefusalException($violation)';
}

/// The cells of a sheet that break a constraint of their column.
final class SheetConstraintViolations {
  SheetConstraintViolations._(this._byCell);

  static final none = SheetConstraintViolations._(const {});

  final Map<(RowId, ColumnId), List<ConstraintViolation>> _byCell;

  bool get isEmpty => _byCell.isEmpty;

  List<ConstraintViolation> of(RowId rowId, ColumnId columnId) =>
      _byCell[(rowId, columnId)] ?? const [];

  /// The cells, each with its constraints broken.
  Iterable<((RowId, ColumnId), List<ConstraintViolation>)> get cells =>
      _byCell.entries.map((entry) => (entry.key, entry.value));

  int countOfCellsWhoseWorstIs(ConstraintSeverity severity) => _byCell.values
      .where((violations) => worstSeverity(violations) == severity)
      .length;
}

/// `null` when [violations] is empty.
ConstraintSeverity? worstSeverity(Iterable<ConstraintViolation> violations) {
  ConstraintSeverity? worst;
  for (final violation in violations) {
    if (violation.severity == ConstraintSeverity.error) {
      return ConstraintSeverity.error;
    }
    worst = ConstraintSeverity.warning;
  }
  return worst;
}

/// Every constraint broken in [rows], the rows of the sheet of [columns].
SheetConstraintViolations sheetConstraintViolations(
  Iterable<ColumnDef> columns,
  List<SheetRow> rows,
) {
  final byCell = <(RowId, ColumnId), List<ConstraintViolation>>{};
  for (final column in columns) {
    if (column.constraints.isEmpty || !column.type.acceptsConstraints) {
      continue;
    }
    final rowsByUniqueKey = column.type.acceptsUniqueConstraint
        ? _rowsByUniqueKey(column, rows)
        : const <Object, List<SheetRow>>{};
    for (final row in rows) {
      final violations = _violationsOfCell(
        column,
        row,
        row[column.id],
        rowsWithSameValue: (key) => rowsByUniqueKey[key] ?? const [],
      );
      if (violations.isNotEmpty) byCell[(row.id, column.id)] = violations;
    }
  }
  return SheetConstraintViolations._(byCell);
}

/// The first error-level constraint of [column] that [value] would break in
/// [row], or `null` if it may be written. Warnings never refuse a value.
///
/// [sheetRows] are the rows of the sheet, needed only by a unique constraint
/// at error level (see [ColumnConstraints.refusesDuplicates]); [row] among
/// them is ignored.
ConstraintViolation? constraintRefusingValue(
  ColumnDef column,
  SheetRow row,
  CellValue? value, {
  Iterable<SheetRow> sheetRows = const [],
}) {
  if (!column.type.acceptsConstraints) return null;
  final constraints = column.constraints;
  if (!constraints.refusesAnything) return null;
  final otherRows = [
    for (final other in sheetRows)
      if (other.id != row.id) other,
  ];
  final violations = _violationsOfCell(
    column,
    row.withCell(column.id, value),
    value,
    rowsWithSameValue: (key) => [
      for (final other in otherRows)
        if (_uniqueKey(other[column.id]) == key) other,
    ],
  );
  for (final violation in violations) {
    if (violation.severity == ConstraintSeverity.error) return violation;
  }
  return null;
}

extension ErrorLevelConstraints on ColumnConstraints {
  bool get refusesAnything => [
    notEmpty,
    unique,
    minimum?.severity,
    maximum?.severity,
  ].contains(ConstraintSeverity.error);

  bool get refusesDuplicates => unique == ConstraintSeverity.error;
}

/// [rowsWithSameValue] gives, for the unique key of [value], the rows that
/// hold it, [row] included or not.
List<ConstraintViolation> _violationsOfCell(
  ColumnDef column,
  SheetRow row,
  CellValue? value, {
  required List<SheetRow> Function(Object key) rowsWithSameValue,
}) {
  final constraints = column.constraints;
  final violations = <ConstraintViolation>[];
  if (value == null) {
    // A row without any value is not filled in yet.
    if (constraints.notEmpty case final severity? when !row.isEmpty) {
      violations.add(
        ConstraintViolation(
          column: column,
          kind: ConstraintKind.notEmpty,
          severity: severity,
        ),
      );
    }
    return violations;
  }
  if (constraints.unique case final severity?
      when column.type.acceptsUniqueConstraint) {
    final key = _uniqueKey(value);
    final other = key == null
        ? null
        : rowsWithSameValue(key)
              .where((other) => other.id != row.id)
              .firstOrNull;
    if (other != null) {
      violations.add(
        ConstraintViolation(
          column: column,
          kind: ConstraintKind.unique,
          severity: severity,
          rowWithSameValue: other,
        ),
      );
    }
  }
  if (column.type.acceptsBoundConstraints) {
    final minimum = constraints.minimum;
    if (minimum != null && (_compare(value, minimum.value) ?? 0) < 0) {
      violations.add(
        ConstraintViolation(
          column: column,
          kind: ConstraintKind.minimum,
          severity: minimum.severity,
          bound: minimum.value,
        ),
      );
    }
    final maximum = constraints.maximum;
    if (maximum != null && (_compare(value, maximum.value) ?? 0) > 0) {
      violations.add(
        ConstraintViolation(
          column: column,
          kind: ConstraintKind.maximum,
          severity: maximum.severity,
          bound: maximum.value,
        ),
      );
    }
  }
  return violations;
}

Map<Object, List<SheetRow>> _rowsByUniqueKey(
  ColumnDef column,
  List<SheetRow> rows,
) {
  if (column.constraints.unique == null) return const {};
  final byKey = <Object, List<SheetRow>>{};
  for (final row in rows) {
    final key = _uniqueKey(row[column.id]);
    if (key != null) (byKey[key] ??= []).add(row);
  }
  return byKey;
}

/// Two values with the same key are the same value for a unique constraint.
Object? _uniqueKey(CellValue? value) => switch (value) {
  null => null,
  TextValue(:final text) => text.trim().toLowerCase(),
  _ => value,
};

/// Negative when [value] comes before [bound]; `null` when they do not
/// compare (a value of another type).
int? _compare(CellValue value, CellValue bound) => switch ((value, bound)) {
  (NumberValue(number: final a), NumberValue(number: final b)) => a.compareTo(
    b,
  ),
  (DateValue(date: final a), DateValue(date: final b)) => a.compareTo(b),
  (DurationValue(duration: final a), DurationValue(duration: final b)) =>
    a.compareTo(b),
  _ => null,
};
