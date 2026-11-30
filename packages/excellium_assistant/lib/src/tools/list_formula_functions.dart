import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

const String _formulaSyntax =
    'A formula combines numbers, columns, the operators + - × / (* is '
    'accepted for ×), parentheses and functions. A column is cited by its '
    'name, in square brackets when the name has spaces or punctuation '
    '([Prix unitaire]), or by its letter; case and accents do not matter. '
    'The arguments of a function are separated by semicolons: '
    'Arrondi(Prix; 2). Numbers take a decimal comma or point. There is no '
    'text, no condition and no comparison. '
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
              },
              'example': function.example,
            },
        ],
      },
    );
