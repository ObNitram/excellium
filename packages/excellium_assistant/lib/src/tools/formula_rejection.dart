import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';

/// Tells the model what is wrong with a formula or a calculation, so that it
/// can write it again.
ToolRejection formulaRejection(FormulaError error) {
  final detail = error.detail;
  final reason = switch (error.code) {
    FormulaErrorCode.unexpectedCharacter => 'unexpected character "$detail"',
    FormulaErrorCode.missingBracket => 'a closing bracket "]" is missing',
    FormulaErrorCode.missingParenthesis => 'a closing parenthesis is missing',
    FormulaErrorCode.incomplete => 'it ends too early',
    FormulaErrorCode.unexpectedToken => 'unexpected "$detail"',
    FormulaErrorCode.strayArgumentSeparator =>
      'a semicolon only separates the arguments of a function',
    FormulaErrorCode.unknownColumn =>
      'no column of the sheet is called "$detail"',
    FormulaErrorCode.unknownFunction => 'there is no function "$detail"',
    FormulaErrorCode.wrongArgumentCount =>
      'function $detail takes a different number of arguments',
    FormulaErrorCode.notNumeric =>
      'column "$detail" is not numeric: it can only be counted, with '
          'Nombre($detail)',
    FormulaErrorCode.textNotComputable =>
      'the text $detail can only be compared, as in Statut = $detail; a '
          'formula does not give text',
    FormulaErrorCode.missingQuote => 'a closing quote is missing',
    FormulaErrorCode.notComparable =>
      'two values of different natures are compared: a text compares with a '
          'text, a date with a date, a number with a number, a duration, a '
          'percentage or a checkbox',
    FormulaErrorCode.conditionExpected =>
      'function $detail expects a condition: a comparison such as '
          'Statut = "Fait", a Boolean column, or a number (true when it is '
          'not zero)',
    FormulaErrorCode.mixedResults =>
      'function $detail chooses among values of different natures (dates, '
          'durations, numbers): give it values of a single nature',
    FormulaErrorCode.datesNotComputable =>
      'a date only accepts adding or subtracting a number of days or a '
          'duration, and subtracting another date, which gives a duration; '
          'among the functions that summarize a column, only Min, Max and '
          'Nombre accept dates',
    FormulaErrorCode.dateExpected =>
      'function $detail expects a date: a Date column, a calculation that '
          'gives dates, or Aujourdhui()',
    FormulaErrorCode.eventExpected =>
      'function $detail expects an Event column',
    FormulaErrorCode.multipleNotCombinable =>
      'a function applied to several columns gives several results, which '
          'cannot be combined: keep a single column there',
    FormulaErrorCode.cyclic => 'it depends on itself',
    FormulaErrorCode.brokenColumn =>
      'it cites column "$detail", whose own formula is in error',
  };
  return ToolRejection(
    'Rejected: $reason. Nothing was changed. list_formula_functions gives '
    'the syntax and the functions.',
  );
}
