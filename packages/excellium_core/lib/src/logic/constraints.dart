import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/column_constraints.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../ports/formula.dart';
import 'categories.dart';
import 'cell_input.dart';
import 'formulas.dart';

enum ConstraintKind { notEmpty, unique, condition }

/// A cell that breaks a constraint of its column.
@immutable
final class ConstraintViolation {
  const ConstraintViolation({
    required this.column,
    required this.kind,
    required this.severity,
    this.rowWithSameValue,
    this.condition,
  });

  final ColumnDef column;
  final ConstraintKind kind;
  final ConstraintSeverity severity;

  /// For [ConstraintKind.unique]: the first other row that holds the value.
  final SheetRow? rowWithSameValue;

  /// For [ConstraintKind.condition]: the condition that is false for the row.
  final ConstraintCondition? condition;

  @override
  bool operator ==(Object other) =>
      other is ConstraintViolation &&
      other.column.id == column.id &&
      other.kind == kind &&
      other.severity == severity &&
      other.rowWithSameValue?.id == rowWithSameValue?.id &&
      other.rowWithSameValue?.position == rowWithSameValue?.position &&
      other.condition == condition;

  @override
  int get hashCode => Object.hash(
    column.id,
    kind,
    severity,
    rowWithSameValue?.id,
    rowWithSameValue?.position,
    condition,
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
/// [formulas], over the same rows, computes the conditions; without it, they
/// constrain nothing.
SheetConstraintViolations sheetConstraintViolations(
  Iterable<ColumnDef> columns,
  List<SheetRow> rows, {
  SheetFormulas? formulas,
}) {
  final conditions = _ConditionValues(formulas);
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
        conditions: conditions,
      );
      if (violations.isNotEmpty) byCell[(row.id, column.id)] = violations;
    }
  }
  return SheetConstraintViolations._(byCell);
}

/// The first error-level constraint of [column] that [value] would break in
/// [row], or `null` if it may be written. Warnings never refuse a value, and
/// neither do the constraints of the other columns: a value that makes their
/// conditions false is written, and their cells are pointed out.
///
/// [sheetRows] are the rows of the sheet, needed only by a unique constraint
/// or a condition at error level (see
/// [ColumnConstraints.needsSheetRowsToRefuse]); [row] among them is replaced
/// by its new value. [formulasOver] computes the formulas of the sheet over
/// the rows it is given; without it, a condition refuses nothing.
ConstraintViolation? constraintRefusingValue(
  ColumnDef column,
  SheetRow row,
  CellValue? value, {
  Iterable<SheetRow> sheetRows = const [],
  SheetFormulas Function(List<SheetRow> rows)? formulasOver,
}) {
  if (!column.type.acceptsConstraints) return null;
  final constraints = column.constraints;
  if (!constraints.refusesAnything) return null;
  final filled = row.withCell(column.id, value);
  final otherRows = [
    for (final other in sheetRows)
      if (other.id != row.id) other,
  ];
  final violations = _violationsOfCell(
    column,
    filled,
    value,
    rowsWithSameValue: (key) => [
      for (final other in otherRows)
        if (_uniqueKey(other[column.id]) == key) other,
    ],
    // A condition may read the value itself, through the column or a
    // calculation on the whole column.
    conditions: _ConditionValues(
      constraints.refusesByCondition
          ? formulasOver?.call([
              for (final other in sheetRows)
                other.id == row.id ? filled : other,
              if (!sheetRows.any((other) => other.id == row.id)) filled,
            ])
          : null,
    ),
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
    for (final condition in conditions) condition.severity,
  ].contains(ConstraintSeverity.error);

  bool get refusesDuplicates => unique == ConstraintSeverity.error;

  bool get refusesByCondition => conditions.any(
    (condition) => condition.severity == ConstraintSeverity.error,
  );

  bool get needsSheetRowsToRefuse => refusesDuplicates || refusesByCondition;
}

/// Why a condition constrains nothing: its formula does not read or cannot be
/// computed ([error]), or gives something else than true or false
/// ([unitGiven]: numbers, dates).
final class ConditionProblem {
  const ConditionProblem.formulaError(FormulaError this.error)
    : unitGiven = null;

  const ConditionProblem.notTrueOrFalse(FormulaUnit this.unitGiven)
    : error = null;

  final FormulaError? error;
  final FormulaUnit? unitGiven;
}

/// `null` when [formula] gives, row by row, true or false. [formulas] is
/// computed over the rows of the sheet of the column.
ConditionProblem? conditionProblem(String formula, SheetFormulas formulas) {
  if (formula.trim().isEmpty) {
    return const ConditionProblem.formulaError(
      FormulaError(FormulaErrorCode.incomplete),
    );
  }
  final computed = formulas.evaluateForEachRow(formula);
  if (computed.error case final error?) {
    return ConditionProblem.formulaError(error);
  }
  return computed.unit == FormulaUnit.boolean
      ? null
      : ConditionProblem.notTrueOrFalse(computed.unit);
}

/// The conditions of a sheet, each formula evaluated once for all the rows.
final class _ConditionValues {
  _ConditionValues(this._formulas);

  final SheetFormulas? _formulas;
  final Map<String, FormulaColumnValues?> _bySource = {};

  /// `null` when [condition] gives nothing for [row] (`Si` without a third
  /// value), or when its formula does not read or does not give true or
  /// false.
  bool? holds(ConstraintCondition condition, SheetRow row) {
    final formulas = _formulas;
    if (formulas == null) return null;
    final computed = _bySource.putIfAbsent(condition.formula, () {
      final computed = formulas.evaluateForEachRow(condition.formula);
      return computed.hasError || computed.unit != FormulaUnit.boolean
          ? null
          : computed;
    });
    return switch (computed?.values[row.id]) {
      null => null,
      final value => value != 0,
    };
  }
}

/// [rowsWithSameValue] gives, for the unique key of [value], the rows that
/// hold it, [row] included or not.
List<ConstraintViolation> _violationsOfCell(
  ColumnDef column,
  SheetRow row,
  CellValue? value, {
  required List<SheetRow> Function(Object key) rowsWithSameValue,
  required _ConditionValues conditions,
}) {
  final constraints = column.constraints;
  final violations = <ConstraintViolation>[];
  // A cell that only holds what a deleted category left shows nothing.
  final holdsNothing =
      value == null ||
      value is CategoryValue && column.categoryNamesOf(value).isEmpty;
  if (holdsNothing) {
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
  for (final condition in constraints.conditions) {
    if (conditions.holds(condition, row) != false) continue;
    violations.add(
      ConstraintViolation(
        column: column,
        kind: ConstraintKind.condition,
        severity: condition.severity,
        condition: condition,
      ),
    );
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
