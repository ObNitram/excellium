import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

const String _formulaSyntax =
    'A formula combines numbers, columns, the operators + - × / (* is '
    'accepted for ×), parentheses and functions. A column is cited by its '
    'name, in square brackets when the name has spaces or punctuation '
    '([Prix unitaire]), or by its letter; case and accents do not matter. '
    'The arguments of a function are separated by semicolons: '
    'Arrondi(Prix; 2); each argument may be a number or a column. A function '
    'without argument keeps its parentheses: Aujourdhui(). Numbers take a '
    'decimal comma or point. '
    'Values compare with = <> < <= > >=, which give true or false, shown as '
    'a checkbox: Budget > 1000, Échéance < Aujourdhui(). A text is written '
    'in double quotes and only compared, without regard to case, with a Text '
    'or single Category column: Statut = "Fait"; a formula never gives text. '
    'An empty cell only equals an empty cell ("" stands for one): Statut <> '
    '"Fait" holds for a row without status, and a comparison with < or > '
    'and an empty cell is false. A condition is a comparison, a Boolean '
    'column, or a number, true when it is not zero: Si(Validé; Budget; 0), '
    'Somme.Si(Budget; Statut = "Fait"; Validé), where every condition must '
    'hold. A comparison is not chained: write Et(A > 1; A < 5). '
    'A fixed duration is written as in a Duration cell, with its units: '
    '1 j 2 h 30 min, 1j2h120m, 2h30, 90 min, 1,5 j, 1:30 (j or jour, h or '
    'heure, min or minute, s or seconde; the amounts are free). '
    'A date plus or minus a number of days, or a duration, gives a date: '
    'Échéance + 1j12h; the difference of two dates is a duration: '
    'Échéance - Aujourdhui(). A duration multiplied or divided by a number '
    'stays a duration: 1h30 × Quantité. An Event column is read with '
    'Début, Fin and Durée. '
    'A formula column holds one formula, computed for each row: '
    'Quantité × Prix. A function that applies to a whole column gives the '
    'same value on every row. '
    'A calc cell, below the table, holds either a label or a calculation '
    'over the whole table, which starts with "=": =Somme(Budget). A '
    'function given several columns there gives one result per column: '
    '=Somme(Budget; Durée).';

AssistantTool listFormulaFunctions(WorkbookToolContext context) =>
    AssistantTool(
      name: 'list_formula_functions',
      description:
          'Gives the syntax of formulas and calc cells and the functions '
          'they can use, with an example of each. The language is specific '
          'to this application, with French function names: call this '
          'before writing a formula or a calculation.',
      inputSchema: ToolSchema.object(),
      activityLabel: 'Lecture des fonctions de formule',
      run: (input) async => {
        'syntax': _formulaSyntax,
        'functions': [
          for (final function in context.formulaEngine.functions)
            {
              'name': function.name,
              'applies_to': switch (function.kind) {
                FormulaFunctionKind.column => 'a whole column, to one value',
                FormulaFunctionKind.row => 'each row',
                FormulaFunctionKind.value => 'nothing, gives one value',
              },
              'example': function.example,
            },
        ],
      },
    );
