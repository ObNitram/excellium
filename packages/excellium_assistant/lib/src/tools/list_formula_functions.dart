import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

const String _formulaSyntax =
    'A formula combines numbers, columns, the operators + - × / ^ (* is '
    'accepted for ×), parentheses and functions. The power reads as in '
    'mathematics: -2^2 is -4, 2^3^2 is 2^9. A number written in the formula '
    'may be followed by %: 20 % is a percentage. A percentage keeps its '
    'points while the result stays a percentage (Avancement + 10 %, '
    'Moyenne(Avancement)) and in a comparison, where a number written alone '
    'is in points (Avancement >= 50); when it becomes a plain number, it '
    'counts as its fraction, as in Excel: Prix × 20 % is Prix × 0,2, 1 + TVA '
    'is 1,2 for a VAT of 20 %. A column is cited by its '
    'name, in square brackets when the name has spaces or punctuation '
    '([Prix unitaire]), or by its letter; case and accents do not matter. '
    'The arguments of a function are separated by semicolons: '
    'Arrondi(Prix; 2); each argument may be a number or a column. A function '
    'without argument keeps its parentheses: Aujourdhui(). Numbers take a '
    'decimal comma or point. '
    'Values compare with = <> < <= > >=, which give true or false, shown as '
    'a checkbox: Budget > 1000, Échéance < Aujourdhui(). A text is written '
    'in double quotes (a quote inside is doubled: "Dit ""oui"""); it compares '
    'without regard to case with a Text or single Category column: Statut = '
    '"Fait". A formula may give text: & joins texts, Prénom & " " & Nom, '
    'and comes after + and -; any other value enters a text as its cell '
    'shows it: "Échéance : " & Échéance gives "Échéance : 04/12/2026", a '
    'number 1200,5, a percentage 60 %, a duration 6 h 30 min, a checkbox '
    'Vrai or Faux. Si and Choisir choose among texts too: Si(Avancement = '
    '100; "Fait"; "En cours"). A text does not enter a calculation: Cnum '
    'reads a number written in a text. Texte writes a value in a format: '
    'Texte(Budget; "# ##0,00 €"), Texte(Échéance; "jjjj j mmmm"). The '
    'functions that read a text take an empty cell as an empty text. Vrai '
    'and Faux may be written without parentheses. '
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
    'Début, Fin and Durée. Maintenant() gives the date and the time, to the '
    'minute, and is computed again every minute; a computed date with a time '
    'shows it. '
    'A formula column holds one formula, computed for each row: '
    'Quantité × Prix. A function that applies to a whole column gives the '
    'same value on every row. '
    'A calc cell, below the table, holds either a label or a calculation '
    'over the whole table, which starts with "=": =Somme(Budget). As in '
    'Excel, a function that applies to a whole column, given several '
    'columns of the same nature, puts their values together: Max(Devis; '
    'Facture) is the largest value of both columns. One that takes a '
    'parameter after its column takes a single column: '
    'Grande.Valeur(Budget; 2). To compare columns on each row, use Max.Ligne '
    'and Min.Ligne. '
    'A dot follows a Reference column to the row it points to, in its linked '
    'sheet: Responsable.Salaire, [Chef de projet].[Date d\'entrée], and goes '
    'on from sheet to sheet: Responsable.Équipe.Nom. A sheet that has a '
    'Reference column pointing to this sheet is cited by its name, and gives '
    'the rows that point to each row: in Équipe, Nombre(Tâches), '
    'Somme(Tâches.Budget); when it points here through several Reference '
    'columns, the one to follow is named right after it: '
    'Somme(Tâches.Relecteur.Budget). A column wins over a sheet of the same '
    'name. When a row may have several linked rows (a Reference column that '
    'allows several, or a sheet that points here), each row holds a list: '
    'the functions that apply to a whole column summarize the list of each '
    'row, Somme(Projets.Budget), Nombre(Projets), Joindre.Texte(", "; Vrai; '
    'Projets.Nom); a list alone shows its values separated by commas; any '
    'other calculation on it is rejected. Somme(Budget) still sums the whole '
    'column. A Several categories or Reference column enters a text as its '
    'cell shows it, its values separated by commas: Contient(Étiquettes; '
    '"Urgent"), Responsable = "Alice". Nombre.Éléments(Étiquettes) counts '
    'the values of each cell, Nombre.Éléments(Projets) the linked rows; '
    'Nombre(Étiquettes) counts the filled cells of the column.';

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
              'gives': _resultText(function.result),
              'example': function.example,
            },
        ],
      },
    );

String _resultText(FormulaResultType result) => switch (result) {
  FormulaResultType(unit: final unit?, :final keepsTheTimeOfDay) =>
    switch (unit) {
      FormulaUnit.number => 'a number',
      FormulaUnit.percent => 'a percentage',
      FormulaUnit.duration => 'a duration',
      FormulaUnit.date => keepsTheTimeOfDay ? 'a date and time' : 'a date',
      FormulaUnit.boolean => 'true or false',
      FormulaUnit.text => 'a text',
    },
  FormulaResultType(:final sameAsParameter) =>
    'the same type as its argument "$sameAsParameter"',
};
