import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/column_constraints.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../ports/formula.dart';
import 'cell_input.dart';
import 'formulas.dart';

enum ConstraintKind { notEmpty, unique, minimum, maximum }

/// A cell that breaks a constraint of its column.
@immutable
final class ConstraintViolation {
  const ConstraintViolation({
    required this.column,
    required this.kind,
    required this.severity,
    this.bound,
    this.boundFormula,
    this.rowWithSameValue,
  });

  final ColumnDef column;
  final ConstraintKind kind;
  final ConstraintSeverity severity;

  /// The minimum or the maximum that is crossed; for a computed bound, what
  /// its formula gives for the row.
  final CellValue? bound;

  /// The formula of a computed bound, without the leading `=`.
  final String? boundFormula;

  /// For [ConstraintKind.unique]: the first other row that holds the value.
  final SheetRow? rowWithSameValue;

  @override
  bool operator ==(Object other) =>
      other is ConstraintViolation &&
      other.column.id == column.id &&
      other.kind == kind &&
      other.severity == severity &&
      other.bound == bound &&
      other.boundFormula == boundFormula &&
      other.rowWithSameValue?.id == rowWithSameValue?.id &&
      other.rowWithSameValue?.position == rowWithSameValue?.position;

  @override
  int get hashCode => Object.hash(
    column.id,
    kind,
    severity,
    bound,
    boundFormula,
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
/// [formulas], over the same rows, computes the bounds written as a formula;
/// without it, they constrain nothing.
SheetConstraintViolations sheetConstraintViolations(
  Iterable<ColumnDef> columns,
  List<SheetRow> rows, {
  SheetFormulas? formulas,
}) {
  final bounds = _BoundValues(formulas);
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
        bounds: bounds,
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
/// or a computed bound at error level (see
/// [ColumnConstraints.needsSheetRowsToRefuse]); [row] among them is replaced
/// by its new value. [formulasOver] computes the formulas of the sheet over
/// the rows it is given; without it, a computed bound refuses nothing.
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
    // A bound may read the value itself, through the column it cites or a
    // calculation on the whole column.
    bounds: _BoundValues(
      constraints.refusesByComputedBound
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
    minimum?.severity,
    maximum?.severity,
  ].contains(ConstraintSeverity.error);

  bool get refusesDuplicates => unique == ConstraintSeverity.error;

  bool get refusesByComputedBound => [minimum, maximum].any(
    (bound) =>
        bound?.formula != null && bound!.severity == ConstraintSeverity.error,
  );

  bool get needsSheetRowsToRefuse =>
      refusesDuplicates || refusesByComputedBound;

  bool get hasComputedBound =>
      minimum?.formula != null || maximum?.formula != null;
}

/// Why the formula of a computed bound constrains nothing: it does not read or
/// cannot be computed ([error]), or it gives values of another kind than the
/// column ([unitGiven]: a date for a column of numbers).
final class ComputedBoundProblem {
  const ComputedBoundProblem.formulaError(FormulaError this.error)
    : unitGiven = null;

  const ComputedBoundProblem.wrongUnit(FormulaUnit this.unitGiven)
    : error = null;

  final FormulaError? error;
  final FormulaUnit? unitGiven;
}

/// `null` when [formula] gives, row by row, values that a bound of [column]
/// can be compared with. [formulas] is computed over the rows of its sheet.
ComputedBoundProblem? computedBoundProblem(
  ColumnDef column,
  String formula,
  SheetFormulas formulas,
) {
  if (formula.trim().isEmpty) {
    return const ComputedBoundProblem.formulaError(
      FormulaError(FormulaErrorCode.incomplete),
    );
  }
  final computed = formulas.evaluateForEachRow(formula);
  if (computed.error case final error?) {
    return ComputedBoundProblem.formulaError(error);
  }
  return _unitSuits(computed.unit, column.type)
      ? null
      : ComputedBoundProblem.wrongUnit(computed.unit);
}

bool _unitSuits(FormulaUnit unit, ColumnType type) => switch (type) {
  ColumnType.number || ColumnType.percent || ColumnType.quantity =>
    unit == FormulaUnit.number || unit == FormulaUnit.percent,
  ColumnType.date => unit == FormulaUnit.date,
  ColumnType.duration => unit == FormulaUnit.duration,
  _ => false,
};

/// The values of the bounds of a sheet, each computed bound evaluated once for
/// all the rows. Values are compared as the formula engine counts them: dates
/// in days, durations in hours.
final class _BoundValues {
  _BoundValues(this._formulas);

  final SheetFormulas? _formulas;
  final Map<String, FormulaColumnValues?> _computedBySource = {};

  /// `null` when the bound gives nothing for [row].
  ({double number, CellValue shown})? of(
    ColumnDef column,
    ConstraintBound bound,
    SheetRow row,
  ) {
    if (bound.value case final value?) {
      final number = _asNumber(value);
      return number == null ? null : (number: number, shown: value);
    }
    final computed = _computed(column, bound.formula!);
    final number = computed?.values[row.id];
    if (computed == null || number == null) return null;
    final shown = formulaAsCell(number, computed.unit)?.value;
    return shown == null ? null : (number: number, shown: shown);
  }

  FormulaColumnValues? _computed(ColumnDef column, String formula) {
    final formulas = _formulas;
    if (formulas == null) return null;
    return _computedBySource.putIfAbsent(formula, () {
      final computed = formulas.evaluateForEachRow(formula);
      return computed.hasError || !_unitSuits(computed.unit, column.type)
          ? null
          : computed;
    });
  }
}

/// As the formula engine counts it.
double? _asNumber(CellValue value) => switch (value) {
  NumberValue(:final number) => number,
  DateValue(:final date) =>
    date.millisecondsSinceEpoch / Duration.millisecondsPerDay,
  DurationValue(:final duration) =>
    duration.inMicroseconds / Duration.microsecondsPerHour,
  _ => null,
};

/// [rowsWithSameValue] gives, for the unique key of [value], the rows that
/// hold it, [row] included or not.
List<ConstraintViolation> _violationsOfCell(
  ColumnDef column,
  SheetRow row,
  CellValue? value, {
  required List<SheetRow> Function(Object key) rowsWithSameValue,
  required _BoundValues bounds,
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
  final number = _asNumber(value);
  if (column.type.acceptsBoundConstraints && number != null) {
    for (final (kind, bound) in [
      (ConstraintKind.minimum, constraints.minimum),
      (ConstraintKind.maximum, constraints.maximum),
    ]) {
      if (bound == null) continue;
      final limit = bounds.of(column, bound, row);
      if (limit == null) continue;
      final crossed = kind == ConstraintKind.minimum
          ? number < limit.number
          : number > limit.number;
      if (!crossed) continue;
      violations.add(
        ConstraintViolation(
          column: column,
          kind: kind,
          severity: bound.severity,
          bound: limit.shown,
          boundFormula: bound.formula,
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
