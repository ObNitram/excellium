import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'cell_json.dart';
import 'column_types.dart';
import 'constraints_json.dart';
import 'formula_rejection.dart';

AssistantTool setColumnConstraints(
  WorkbookToolContext context,
) => AssistantTool(
  name: 'set_column_constraints',
  description:
      'Replaces the constraints of a column: those left out or null are '
      'removed, so send every constraint the column must keep '
      '(get_workbook_structure gives the current ones). Each constraint has a '
      'severity: "warning" lets a value in and points it out to the user, '
      '"error" refuses it when it is entered, by the user or by set_cells and '
      'add_rows. Values already in the column stay, even those that break an '
      'error-level constraint. not_empty: a cell cannot stay empty in a row '
      'that holds other values. unique: no two rows hold the same value '
      '(texts are compared without their capitals); not for boolean columns. '
      'minimum and maximum: for number, percent, quantity (in the unit of '
      'the column), date and duration columns; either a fixed "value", '
      'written like a cell value, or a "formula" computed for each row, '
      'written like that of a formula column: another column ("Début"), a '
      'calculation ("Budget × 1,1") or "Aujourdhui()". A row for which the '
      'formula gives nothing is not constrained by it. A formula column has '
      'no constraint. Returns the number of cells of the '
      'sheet that break a constraint.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the column.'),
      'not_empty': _severityProperty('Severity of the not_empty constraint.'),
      'unique': _severityProperty('Severity of the unique constraint.'),
      'minimum': _boundProperty('The smallest value allowed.'),
      'maximum': _boundProperty('The largest value allowed.'),
    },
    required: ['column_id'],
  ),
  activityLabel: 'Contraintes d\'une colonne',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    final type = column.type;
    final formulas = SheetFormulas(
      engine: context.formulaEngine,
      columns: await context.columns(column.sheetId),
      rows: await context.rows(column.sheetId),
      now: context.clock(),
      linkedSheets: await context.service.linkedSheetsOf(column.sheetId),
    );
    if (!type.acceptsConstraints) {
      throw ToolRejection(
        'Column "${column.label}" is ${aColumnOfType(type)}: its values are '
        'computed, it has no constraint.',
      );
    }
    final unique = _severity(input, 'unique');
    if (unique != null && !type.acceptsUniqueConstraint) {
      throw ToolRejection(
        'Column "${column.label}" is ${aColumnOfType(type)}: it cannot have a '
        'unique constraint.',
      );
    }
    ConstraintBound? bound(String property) {
      final source = input[property];
      if (source == null) return null;
      if (!type.acceptsBoundConstraints) {
        throw ToolRejection(
          'Column "${column.label}" is ${aColumnOfType(type)}: only number, '
          'percent, quantity, date and duration columns have a $property.',
        );
      }
      final bound = source is Map
          ? ToolInput(source.cast<String, Object?>())
          : throw ToolRejection(
              '"$property" must be an object with "value" or "formula", and '
              '"severity".',
            );
      final severity = _severity(bound, 'severity');
      if (severity == null) {
        throw ToolRejection('"$property" needs a severity.');
      }
      if (bound.optionalString('formula') case final formula?) {
        final trimmed = formula.trim();
        switch (computedBoundProblem(column, trimmed, formulas)) {
          case ComputedBoundProblem(:final error?):
            throw formulaRejection(error);
          case ComputedBoundProblem(:final unitGiven?):
            throw ToolRejection(
              'The formula of "$property" gives ${_kindOf(unitGiven)} values, '
              'which do not compare with the values of '
              '${aColumnOfType(type)}.',
            );
          case _:
            return ConstraintBound.computed(trimmed, severity);
        }
      }
      final value = cellValueFromJson(bound['value'], column);
      if (value == null) {
        throw ToolRejection('"$property" needs a value or a formula.');
      }
      return ConstraintBound(value, severity);
    }

    final constraints = ColumnConstraints(
      notEmpty: _severity(input, 'not_empty'),
      unique: unique,
      minimum: bound('minimum'),
      maximum: bound('maximum'),
    );
    await context.service.setColumnConstraints(column, constraints);

    final columns = await context.columns(column.sheetId);
    final violations = sheetConstraintViolations(
      columns,
      await context.rows(column.sheetId),
    );
    final updated = columns.firstWhere((other) => other.id == column.id);
    return {
      'column_id': column.id.value,
      'constraints': constraintsToJson(updated),
      'cells_breaking_a_constraint': violations.cells.length,
    };
  },
);

Map<String, Object?> _severityProperty(String description) => ToolSchema.string(
  '$description Leave it out to remove the constraint.',
  oneOf: [for (final severity in ConstraintSeverity.values) severity.name],
);

Map<String, Object?> _boundProperty(String description) => ToolSchema.object(
  description:
      '$description Leave it out to remove it. Its value is written like a '
      'cell of the column.',
  properties: {
    'value': {'description': 'A fixed bound, like a cell value.'},
    'formula': ToolSchema.string(
      'Instead of "value": a formula computed for each row, without a '
      'leading "=".',
    ),
    'severity': ToolSchema.string(
      'Severity of this bound.',
      oneOf: [for (final severity in ConstraintSeverity.values) severity.name],
    ),
  },
  required: ['severity'],
);

String _kindOf(FormulaUnit unit) => switch (unit) {
  FormulaUnit.number || FormulaUnit.percent => 'number',
  FormulaUnit.date => 'date',
  FormulaUnit.duration => 'duration',
  FormulaUnit.boolean => 'true or false',
  FormulaUnit.text => 'text',
};

ConstraintSeverity? _severity(ToolInput input, String property) {
  final name = input.optionalString(property);
  if (name == null) return null;
  return ConstraintSeverity.values.asNameMap()[name] ??
      (throw ToolRejection(
        '"$property" must be "warning" or "error", not "$name".',
      ));
}
