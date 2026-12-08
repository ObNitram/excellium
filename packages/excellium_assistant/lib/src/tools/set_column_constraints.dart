import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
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
      'conditions: formulas that must be true for each row, written like that '
      'of a formula column and citing the column by its name: a minimum '
      '("Prix >= 0", "Fin >= Début", "Échéance >= Date(2026; 1; 1)"), a '
      'maximum ("Remise <= Prix × 0,2", "Durée <= 8 h"), or any rule '
      '("Et(Quantité > 0; Quantité <= Stock)", "Ou(Non(Terminé); '
      'Fin <= Aujourdhui())"); each with its severity and an optional message '
      'that explains the rule to the user. An empty cell is not checked '
      'against the conditions, nor a row for which the formula gives nothing. '
      'A cited cell that is empty makes a comparison false, as in any '
      'formula: write "Ou(Estvide(Début); Fin >= Début)" to accept a row '
      'without a start. '
      'A condition only refuses a value written in its own column: a value '
      'of another column that makes it false is written, and the cell of the '
      'condition is pointed out. A formula column has no constraint. Returns '
      'the number of cells of the sheet that break a constraint.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the column.'),
      'not_empty': _severityProperty('Severity of the not_empty constraint.'),
      'unique': _severityProperty('Severity of the unique constraint.'),
      'conditions': ToolSchema.array(
        'Formulas that must be true for each row. Leave it out to remove '
        'them all.',
        items: ToolSchema.object(
          properties: {
            'formula': ToolSchema.string(
              'Written like that of a formula column, without a leading '
              '"=", and giving true or false: a comparison (= <> < <= > >=), '
              'a boolean column, or Et(…), Ou(…), Non(…).',
            ),
            'severity': ToolSchema.string(
              'Severity of this condition.',
              oneOf: [
                for (final severity in ConstraintSeverity.values) severity.name,
              ],
            ),
            'message': ToolSchema.string(
              'Optional: a short sentence in French, shown to the user '
              'instead of the formula when the condition is false.',
            ),
          },
          required: ['formula', 'severity'],
        ),
      ),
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
    final conditions = [
      for (final (index, condition) in input.objects('conditions').indexed)
        _condition(condition, 'conditions[$index]', formulas),
    ];

    final constraints = ColumnConstraints(
      notEmpty: _severity(input, 'not_empty'),
      unique: unique,
      conditions: conditions,
    );
    await context.service.setColumnConstraints(column, constraints);

    final columns = await context.columns(column.sheetId);
    final rows = await context.rows(column.sheetId);
    final violations = sheetConstraintViolations(
      columns,
      rows,
      formulas: SheetFormulas(
        engine: context.formulaEngine,
        columns: columns,
        rows: rows,
        now: context.clock(),
        linkedSheets: await context.service.linkedSheetsOf(column.sheetId),
      ),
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

ConstraintCondition _condition(
  ToolInput condition,
  String property,
  SheetFormulas formulas,
) {
  final severity = _severity(condition, 'severity');
  if (severity == null) throw ToolRejection('"$property" needs a severity.');
  final formula = condition.string('formula').trim();
  switch (conditionProblem(formula, formulas)) {
    case ConditionProblem(:final error?):
      throw formulaRejection(error);
    case ConditionProblem(:final unitGiven?):
      throw ToolRejection(
        'The formula of "$property" gives ${_kindOf(unitGiven)} values, not '
        'true or false: compare them, for example "$formula > 0".',
      );
    case _:
      return ConstraintCondition(
        formula,
        severity,
        message: condition.optionalString('message')?.trim() ?? '',
      );
  }
}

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
