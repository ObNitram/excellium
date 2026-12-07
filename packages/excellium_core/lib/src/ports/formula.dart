import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// Port of the formula engine.
///
/// The core and the application only know these types. The engine itself lives
/// in another package (`excellium_formula` today), so it can be rewritten or
/// replaced without touching the rest.
///
/// The engine knows neither sheets nor cells. It receives a text and a
/// [FormulaScope] that gives it a series of values for a column name, and
/// returns a [FormulaOutcome].

/// - [duration]: the value is a number of hours.
/// - [date]: the value is a number of days since January 1, 1970, UTC; a time
///   of day is its fraction, as in Excel.
/// - [boolean]: 1 for true, 0 for false; a checkbox, or the result of a
///   comparison.
/// - [text]: the result is a text, not a number ([FormulaTextScalar],
///   [FormulaTextColumn]); no series of numbers has this unit.
enum FormulaUnit { number, percent, duration, date, boolean, text }

@immutable
sealed class FormulaOperand {
  const FormulaOperand();
}

/// One value per row, `null` when the cell is empty.
final class FormulaSeries extends FormulaOperand {
  const FormulaSeries(
    this.values, {
    this.unit = FormulaUnit.number,
    this.filled,
    this.name = '',
  });

  final List<double?> values;
  final FormulaUnit unit;

  /// Displayed name of the column, used to label a result.
  final String name;

  /// Rows counted by a counting function; defaults to those with a value. A
  /// Boolean column counts its checked boxes.
  final List<bool>? filled;

  int get filledCount => filled == null
      ? values.where((v) => v != null).length
      : filled!.where((f) => f).length;
}

/// A Text or single Category column, or a Formula column that gives text: its
/// values can be compared (`Statut = "Fait"`), put together (`Prénom & " " &
/// Nom`), read by the text functions, tested for emptiness and counted, not
/// computed.
final class FormulaTexts extends FormulaOperand {
  const FormulaTexts(this.texts, {required this.name});

  /// `null` when the cell is empty.
  final List<String?> texts;

  /// Displayed name of the column, used to label a result.
  final String name;
}

/// A column whose values the engine does not read (several categories,
/// reference): its non-empty cells can only be counted.
final class FormulaLabels extends FormulaOperand {
  const FormulaLabels(this.filled, {required this.name});

  final List<bool> filled;

  /// Displayed name of the column, for error messages.
  final String name;

  int get filledCount => filled.where((f) => f).length;
}

/// An Event column: the period of each row, `null` when the cell is empty.
final class FormulaPeriods extends FormulaOperand {
  const FormulaPeriods(this.periods, {required this.name});

  final List<FormulaPeriod?> periods;

  /// Displayed name of the column, used to label a result.
  final String name;

  int get filledCount => periods.where((period) => period != null).length;
}

/// The moments are dates of the engine (see [FormulaUnit.date]).
@immutable
final class FormulaPeriod {
  const FormulaPeriod({
    required this.start,
    required this.end,
    required this.allDay,
  });

  final double start;

  /// The last day of an event without time; the end moment otherwise.
  final double end;

  /// Without time: [start] and [end] are whole days, both included.
  final bool allDay;

  @override
  bool operator ==(Object other) =>
      other is FormulaPeriod &&
      other.start == start &&
      other.end == end &&
      other.allDay == allDay;

  @override
  int get hashCode => Object.hash(start, end, allDay);
}

/// A Formula column that cannot be computed: its formula is in error, or it
/// depends on itself ([cyclic]).
final class FormulaBroken extends FormulaOperand {
  const FormulaBroken({required this.name, this.cyclic = false});

  final String name;
  final bool cyclic;
}

abstract interface class FormulaScope {
  /// [name] is either a column name or a column letter. Returns `null` when
  /// there is no such column.
  FormulaOperand? column(String name);

  /// When the formula is computed, on the wall clock: `Aujourdhui()` keeps its
  /// day.
  DateTime get now;

  /// The same moment, read by `Maintenant()`, which keeps its time: reading it
  /// tells the sheet that its results change every minute.
  DateTime get nowWithTheTimeOfDay;

  /// The number of rows the formula is computed on: the length of the series
  /// of every column.
  int get rowCount;
}

enum FormulaErrorCode {
  /// [FormulaError.detail]: the character.
  unexpectedCharacter,

  /// The closing bracket of a column name is missing.
  missingBracket,

  /// The closing parenthesis is missing.
  missingParenthesis,

  /// The formula ends too early.
  incomplete,

  /// [FormulaError.detail]: the token.
  unexpectedToken,

  /// A semicolon outside any function.
  strayArgumentSeparator,

  /// [FormulaError.detail]: the name as written.
  unknownColumn,

  /// [FormulaError.detail]: the name as written.
  unknownFunction,

  /// [FormulaError.detail]: the function name.
  wrongArgumentCount,

  /// A non-numeric column used in a calculation. [FormulaError.detail]: the
  /// column name.
  notNumeric,

  /// A text used in a calculation: `"Fait" + 1`, `Majuscule(Tâche) × 2`.
  /// [FormulaError.detail]: the text as written in the formula, with its
  /// quotes when it is one.
  textNotComputable,

  /// A column whose values cannot be read as texts (several categories, a
  /// reference) used where a text is expected. [FormulaError.detail]: the
  /// column name.
  notText,

  /// A regular expression that cannot be read (`Regex.Test(Code; "[")`).
  /// [FormulaError.detail]: the function name.
  invalidPattern,

  /// The closing quote of a text is missing.
  missingQuote,

  /// Two values of different natures compared: a date with a number, a text
  /// with a number.
  notComparable,

  /// A function was given a date, a text or an event where it expects a
  /// condition. [FormulaError.detail]: the function name.
  conditionExpected,

  /// A function is given values of different natures, which it chooses among
  /// (`Si`) or puts together (`Max(Échéance; Durée)`).
  /// [FormulaError.detail]: the function name.
  mixedNatures,

  /// An operation that makes no sense on dates: a sum, a product, two dates
  /// added together.
  datesNotComputable,

  /// A function was given something else than a date where it expects one.
  /// [FormulaError.detail]: the function name.
  dateExpected,

  /// A function was given something else than an Event column.
  /// [FormulaError.detail]: the function name.
  eventExpected,

  /// The formula depends on itself.
  cyclic,

  /// The formula cites a Formula column in error. [FormulaError.detail]: the
  /// name of that column.
  brokenColumn,
}

@immutable
final class FormulaError {
  const FormulaError(this.code, [this.detail = '']);

  final FormulaErrorCode code;

  /// Depends on [code]: a column name, a function name, a character.
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is FormulaError && other.code == code && other.detail == detail;

  @override
  int get hashCode => Object.hash(code, detail);

  @override
  String toString() => 'FormulaError(${code.name}, $detail)';
}

@immutable
sealed class FormulaOutcome {
  const FormulaOutcome();
}

/// The source text was blank.
final class FormulaEmpty extends FormulaOutcome {
  const FormulaEmpty();
}

final class FormulaFailure extends FormulaOutcome {
  const FormulaFailure(this.error);

  final FormulaError error;

  @override
  String toString() => 'FormulaFailure($error)';
}

/// For example `Somme(Budget)`. [value] is `null` when there is nothing to
/// compute (empty column, division by zero).
final class FormulaScalar extends FormulaOutcome {
  const FormulaScalar(this.value, [this.unit = FormulaUnit.number]);

  final double? value;
  final FormulaUnit unit;

  @override
  String toString() => 'FormulaScalar($value, ${unit.name})';
}

/// One value per row, for example `Quantité × Prix`.
final class FormulaColumn extends FormulaOutcome {
  const FormulaColumn(this.values, [this.unit = FormulaUnit.number]);

  final List<double?> values;
  final FormulaUnit unit;

  @override
  String toString() => 'FormulaColumn($values, ${unit.name})';
}

/// A single text, for example `Joindre.Texte(", "; Vrai; Tâche)`. [text] is
/// `null` when there is nothing to show; it is never empty.
final class FormulaTextScalar extends FormulaOutcome {
  const FormulaTextScalar(this.text);

  final String? text;

  @override
  String toString() => 'FormulaTextScalar($text)';
}

/// One text per row, for example `Prénom & " " & Nom`; `null` on a row without
/// text, never an empty text.
final class FormulaTextColumn extends FormulaOutcome {
  const FormulaTextColumn(this.texts);

  final List<String?> texts;

  @override
  String toString() => 'FormulaTextColumn($texts)';
}

enum FormulaFunctionKind {
  /// Applies to a whole column and returns a single value (Somme, Moyenne…).
  column,

  /// Applies row by row (Arrondi, Abs…).
  row,

  /// Takes nothing and gives a single value (Aujourdhui).
  value,
}

/// What a parameter accepts, shown in the input help.
enum FormulaParameterType {
  /// A column, a calculation or a number written in the formula, whose values
  /// are numbers: number, percentage, quantity, duration or checkbox.
  numeric,

  /// A whole [numeric]: decimals, months.
  integer,

  /// A Date column, or a calculation that gives dates.
  date,

  /// [numeric], or a [date].
  numericOrDate,

  /// An Event column.
  event,

  /// A text: written in quotes, a Text or Category column, or a calculation
  /// that gives one. Any other value is written as it is displayed: `1200,5`,
  /// `60 %`, `04/12/2026`, `6 h 30 min`, `Vrai`.
  text,

  /// A column of any type, whose filled cells are counted or tested.
  anyType,

  /// A comparison (`Statut = "Fait"`), a checkbox, or a number: true when it
  /// is not zero. An empty value is false.
  condition,
}

@immutable
final class FormulaParameterInfo {
  const FormulaParameterInfo(
    this.name,
    this.type, {
    this.optional = false,
    this.repeatable = false,
  });

  /// Its role, in French: `décimales`.
  final String name;
  final FormulaParameterType type;
  final bool optional;

  /// Can be given again: `Somme(Budget; Quantité)`, `Et(A; B; C)`.
  final bool repeatable;

  @override
  bool operator ==(Object other) =>
      other is FormulaParameterInfo &&
      other.name == name &&
      other.type == type &&
      other.optional == optional &&
      other.repeatable == repeatable;

  @override
  int get hashCode => Object.hash(name, type, optional, repeatable);
}

/// What a function gives: always the same nature (`Nombre` gives a number),
/// or that of one of its arguments (`Somme(Durée)` gives a duration).
@immutable
final class FormulaResultType {
  const FormulaResultType.fixed(
    FormulaUnit this.unit, {
    this.keepsTheTimeOfDay = false,
  }) : sameAsParameter = null;

  /// [sameAsParameter] is the name of a parameter of the signature.
  const FormulaResultType.sameAs(String this.sameAsParameter)
    : unit = null,
      keepsTheTimeOfDay = false;

  final FormulaUnit? unit;
  final String? sameAsParameter;

  /// A date with its time, to the minute: `Maintenant()`.
  final bool keepsTheTimeOfDay;

  @override
  bool operator ==(Object other) =>
      other is FormulaResultType &&
      other.unit == unit &&
      other.sameAsParameter == sameAsParameter &&
      other.keepsTheTimeOfDay == keepsTheTimeOfDay;

  @override
  int get hashCode => Object.hash(unit, sameAsParameter, keepsTheTimeOfDay);

  @override
  String toString() => unit != null
      ? 'FormulaResultType.fixed(${unit!.name})'
      : 'FormulaResultType.sameAs($sameAsParameter)';
}

/// Meant for the input help.
@immutable
final class FormulaFunctionInfo {
  const FormulaFunctionInfo({
    required this.name,
    required this.kind,
    this.example = '',
    this.description = '',
    this.signature = const [],
    this.result = const FormulaResultType.fixed(FormulaUnit.number),
  });

  final String name;
  final FormulaFunctionKind kind;

  /// For example `Arrondi(Prix; 2)`.
  final String example;

  /// One sentence, shown when the function is suggested during input.
  final String description;

  /// Its parameters in order, the column or the value first.
  final List<FormulaParameterInfo> signature;

  final FormulaResultType result;

  @override
  bool operator ==(Object other) =>
      other is FormulaFunctionInfo &&
      other.name == name &&
      other.kind == kind &&
      other.example == example &&
      other.description == description &&
      const ListEquality<FormulaParameterInfo>().equals(
        other.signature,
        signature,
      ) &&
      other.result == result;

  @override
  int get hashCode => Object.hash(
    name,
    kind,
    example,
    description,
    Object.hashAll(signature),
    result,
  );
}

abstract interface class FormulaEngine {
  /// In the order in which they should be suggested.
  List<FormulaFunctionInfo> get functions;

  /// Never throws for an incorrect formula: returns a [FormulaFailure].
  FormulaOutcome evaluate(String source, FormulaScope scope);

  /// [source] once the column named [from] is named [to]: each citation of it
  /// is written with the new name. A formula that cannot be read is returned
  /// unchanged.
  String renameColumn(
    String source, {
    required String from,
    required String to,
  });
}

bool sameFormulaValues(List<double?> a, List<double?> b) =>
    const ListEquality<double?>().equals(a, b);
