import 'package:excellium_core/excellium_core.dart';

/// To add a function, write a subclass of [ColumnFunction] (one value for a
/// whole column), [ConditionalColumnFunction] (the same, on the rows that meet
/// conditions), [TextColumnFunction] (one value for whole columns read as
/// texts), [RowFunction] (one value per row), [LogicalFunction] (one value per
/// row, which sees the empty values), [TextFunction] (one value per row, from
/// texts), [PeriodFunction] (one value per event) or [ValueFunction] (a value
/// without argument), then add it to the list given to the engine (see
/// `standardFunctions`). Nothing else has to change: parsing, errors and input
/// help rely on this description.
sealed class FormulaFunction {
  const FormulaFunction();

  /// As written in a formula, for example `Somme` or `Arrondi.Sup`. Case and
  /// accents are ignored on input.
  String get name;

  /// Other accepted names, such as the English name in Excel (`SUM`).
  List<String> get aliases => const [];

  /// Shown in the help, for example `Somme(Budget)`.
  String get example;

  /// One sentence in French, shown when the function is suggested during
  /// input.
  String get description;

  FormulaFunctionKind get kind;

  /// Shown in the help: `Arrondi(valeur : Numérique; [décimales : Entier])`.
  List<FormulaParameterInfo> get signature;

  /// Shown in the help after the signature. Each kind of function deduces it
  /// from how it chooses the unit of its result.
  FormulaResultType get result;

  FormulaFunctionInfo get info => FormulaFunctionInfo(
    name: name,
    kind: kind,
    example: example,
    description: description,
    signature: signature,
    result: result,
  );
}

/// The units a function that takes them gives back unchanged keep the nature of
/// [parameter]; otherwise, a single unit for all of them is the nature of the
/// result.
FormulaResultType _resultFromUnits(
  FormulaParameterInfo parameter,
  List<FormulaUnit> units,
  FormulaUnit Function(FormulaUnit unit) unitFor,
) {
  final results = [for (final unit in units) unitFor(unit)];
  final keepsTheUnit = [
    for (final (index, unit) in units.indexed) results[index] == unit,
  ].every((kept) => kept);
  if (keepsTheUnit && units.length > 1) {
    return FormulaResultType.sameAs(parameter.name);
  }
  return results.toSet().length == 1
      ? FormulaResultType.fixed(results.first)
      : FormulaResultType.sameAs(parameter.name);
}

/// What a value of [type] may be, for the functions that keep its unit.
List<FormulaUnit> _unitsOf(FormulaParameterType type) => switch (type) {
  FormulaParameterType.date => const [FormulaUnit.date],
  FormulaParameterType.numericOrDate => const [
    FormulaUnit.number,
    FormulaUnit.percent,
    FormulaUnit.duration,
    FormulaUnit.date,
  ],
  _ => const [FormulaUnit.number, FormulaUnit.percent, FormulaUnit.duration],
};

final class ColumnInput {
  const ColumnInput({
    required this.numbers,
    required this.cellCount,
    required this.filledCount,
    this.parameters = const [],
  });

  /// Without the empty cells.
  final List<double> numbers;

  /// Empty or not: one per row the formula is computed on.
  final int cellCount;

  /// Numeric or not.
  final int filledCount;

  /// The values of [ColumnFunction.parametersAfterColumn], on one row; a
  /// percentage is given as its fraction.
  final List<double> parameters;

  ColumnInput withParameters(List<double> parameters) => ColumnInput(
    numbers: numbers,
    cellCount: cellCount,
    filledCount: filledCount,
    parameters: parameters,
  );
}

/// Reduces a whole column to a single value (`Somme`, `Moyenne`…). Given
/// several columns, it reduces all their values together, as in Excel; with
/// [parametersAfterColumn], it takes a single column, then its parameters
/// (`Grande.Valeur(Prix; 2)`).
abstract base class ColumnFunction extends FormulaFunction {
  const ColumnFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.column;

  /// False for a function that also accepts non-numeric columns, such as a
  /// count.
  bool get needsNumbers => true;

  /// True if the function makes sense on dates (a minimum, a maximum).
  bool get acceptsDates => false;

  /// Of type [FormulaParameterType.numeric] or [FormulaParameterType.integer];
  /// the optional ones come last. Each one is written in the formula or taken
  /// from a column, row by row.
  List<FormulaParameterInfo> get parametersAfterColumn => const [];

  @override
  List<FormulaParameterInfo> get signature => [
    FormulaParameterInfo(
      'colonne',
      !needsNumbers
          ? FormulaParameterType.anyType
          : acceptsDates
          ? FormulaParameterType.numericOrDate
          : FormulaParameterType.numeric,
      repeatable: parametersAfterColumn.isEmpty,
    ),
    ...parametersAfterColumn,
  ];

  /// A percentage whose result is not a percentage reaches [compute] as its
  /// fraction (`Produit`).
  FormulaUnit unitFor(FormulaUnit unit) => unit;

  @override
  FormulaResultType get result {
    final column = signature.first;
    return _resultFromUnits(column, _unitsOf(column.type), unitFor);
  }

  /// Returns `null` if there is nothing to compute.
  double? compute(ColumnInput input);
}

/// Reduces a column to a single value like its [reduction], keeping only the
/// rows where every condition holds (`Somme.Si(Budget; Statut = "Fait")`).
abstract base class ConditionalColumnFunction extends FormulaFunction {
  const ConditionalColumnFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.column;

  ColumnFunction get reduction;

  /// Without a column: counts the rows that meet the conditions (`Nombre.Si`).
  bool get countsRows => false;

  @override
  FormulaResultType get result => countsRows
      ? const FormulaResultType.fixed(FormulaUnit.number)
      : reduction.result;

  @override
  List<FormulaParameterInfo> get signature => [
    if (!countsRows)
      FormulaParameterInfo('colonne', reduction.signature.first.type),
    const FormulaParameterInfo(
      'condition',
      FormulaParameterType.condition,
      repeatable: true,
    ),
  ];
}

/// Transforms each value (`Arrondi`, `Abs`…).
///
/// Its first argument is the value; the following ones are parameters (the
/// number of decimals of a rounding). Each one is written in the formula or
/// taken from a column, row by row.
abstract base class RowFunction extends FormulaFunction {
  const RowFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.row;

  /// Its type is [FormulaParameterType.numeric] or
  /// [FormulaParameterType.date].
  FormulaParameterInfo get valueParameter =>
      const FormulaParameterInfo('valeur', FormulaParameterType.numeric);

  /// Of type [FormulaParameterType.numeric], [FormulaParameterType.integer] or
  /// [FormulaParameterType.date]; the optional ones come last.
  List<FormulaParameterInfo> get parametersAfterValue => const [];

  int get minParameters =>
      parametersAfterValue.where((parameter) => !parameter.optional).length;
  int get maxParameters => parametersAfterValue.length;

  @override
  List<FormulaParameterInfo> get signature => [
    valueParameter,
    ...parametersAfterValue,
  ];

  /// A rounding keeps the unit of the value (a duration stays a duration); a
  /// square root or a logarithm gives a plain number. A percentage reaches
  /// [compute] in points when the result stays a percentage, as its fraction
  /// otherwise.
  FormulaUnit unitFor(FormulaUnit unit) => unit;

  @override
  FormulaResultType get result =>
      _resultFromUnits(valueParameter, _unitsOf(valueParameter.type), unitFor);

  /// Returns `null` when the value has no result, such as the square root of a
  /// negative number. A date is a number of days (see [FormulaUnit.date]).
  double? compute(double value, List<double> parameters);
}

/// Applies row by row like a [RowFunction], but sees the empty values: an empty
/// argument does not empty its result (`Si`, `Et`, `Estvide`…).
abstract base class LogicalFunction extends FormulaFunction {
  const LogicalFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.row;

  /// How many parameters, at the end of [signature], are given again together
  /// when the last one is repeatable: 2 for the pairs of `Si.Conditions`.
  int get repeatedParameterCount => 1;

  /// `null` for the common unit of the values it chooses among, its
  /// [FormulaParameterType.numericOrDate] parameters (`Si`, `Choisir`).
  FormulaUnit? get unit => FormulaUnit.boolean;

  /// Without a [unit], that of the first value it chooses among: `si vrai`
  /// for `Si`. [compute] then returns one of these values unchanged, which
  /// lets it choose among texts too: `Si(Avancement = 100; "Fait"; "En
  /// cours")`.
  @override
  FormulaResultType get result {
    if (unit case final unit?) return FormulaResultType.fixed(unit);
    final firstValue = signature.firstWhere(
      (parameter) => parameter.type == FormulaParameterType.numericOrDate,
    );
    return FormulaResultType.sameAs(firstValue.name);
  }

  /// One value per argument, on the same row: a condition is 1 or 0, an empty
  /// one being 0; an argument of [FormulaParameterType.anyType] is 1 when it is
  /// filled; any other is `null` when it is empty.
  double? compute(List<double?> arguments);
}

/// A number given to a [TextFunction] with its unit, which `Texte` needs to
/// write it: a date in days, a duration in hours, a percentage in points.
final class FormulaNumber {
  const FormulaNumber(this.value, this.unit);

  final double value;
  final FormulaUnit unit;
}

/// Works on texts, row by row: `Gauche(Nom; 3)`, `Majuscule(Ville)`,
/// `Nbcar(Tâche)`. Each argument is written in the formula or taken from a
/// column.
abstract base class TextFunction extends FormulaFunction {
  const TextFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.row;

  /// [FormulaUnit.text], or what it gives instead: a number (`Nbcar`), true or
  /// false (`Exact`).
  FormulaUnit get unit => FormulaUnit.text;

  @override
  FormulaResultType get result => FormulaResultType.fixed(unit);

  /// One value per argument, on the same row, according to its parameter:
  /// - [FormulaParameterType.text]: a `String`, `""` for an empty value;
  ///   any other value is written as it is displayed.
  /// - [FormulaParameterType.numeric], [FormulaParameterType.integer]: a
  ///   `double`, a percentage as its fraction; [FormulaParameterType.date]:
  ///   a `double`, in days. A row where one of them is empty has no result.
  /// - [FormulaParameterType.anyType]: the `String` of a text, the
  ///   [FormulaNumber] of a number, a date, a duration or a checkbox, `true`
  ///   for any other filled value (an event, categories), `null` when empty.
  /// - [FormulaParameterType.condition]: 1 or 0.
  ///
  /// An optional parameter that is not given is absent from the list. Returns
  /// a `String` when [unit] is [FormulaUnit.text], a `double` otherwise, and
  /// `null` when there is nothing to show; an empty text counts as nothing. A
  /// `FormatException` (a regular expression that cannot be read) rejects the
  /// formula.
  Object? compute(List<Object?> arguments);
}

/// Reduces whole columns, read as texts, to a single value:
/// `Joindre.Texte(", "; Vrai; Tâche)`, `Nombre.Distinct(Statut)`. Given several
/// columns, it reads all their values together, as a [ColumnFunction] does.
abstract base class TextColumnFunction extends FormulaFunction {
  const TextColumnFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.column;

  /// Written before the columns, and read as a [TextFunction] reads its
  /// arguments: the separator of `Joindre.Texte`.
  List<FormulaParameterInfo> get parametersBeforeColumns => const [];

  /// Repeatable, of type [FormulaParameterType.anyType].
  String get columnParameterName => 'colonne';

  @override
  List<FormulaParameterInfo> get signature => [
    ...parametersBeforeColumns,
    FormulaParameterInfo(
      columnParameterName,
      FormulaParameterType.anyType,
      repeatable: true,
    ),
  ];

  /// [FormulaUnit.text] or [FormulaUnit.number].
  FormulaUnit get unit;

  @override
  FormulaResultType get result => FormulaResultType.fixed(unit);

  /// [texts]: one per cell of the columns, in order, written as displayed,
  /// `""` for an empty one. [parameters]: the values of
  /// [parametersBeforeColumns], as [TextFunction.compute] receives them.
  /// Returns as [TextFunction.compute] does.
  Object? compute(List<String> texts, List<Object?> parameters);
}

/// Reads each event of an Event column (`Début`, `Durée`…).
abstract base class PeriodFunction extends FormulaFunction {
  const PeriodFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.row;

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('événement', FormulaParameterType.event),
  ];

  FormulaUnit get unit;

  @override
  FormulaResultType get result => FormulaResultType.fixed(unit);

  double? compute(FormulaPeriod period);
}

/// Takes no argument (`Aujourdhui()`, `Pi()`).
abstract base class ValueFunction extends FormulaFunction {
  const ValueFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.value;

  @override
  List<FormulaParameterInfo> get signature => const [];

  FormulaUnit get unit;

  /// True for `Maintenant()`: its result changes every minute, and the sheet
  /// is computed again for it.
  bool get readsTheTimeOfDay => false;

  @override
  FormulaResultType get result =>
      FormulaResultType.fixed(unit, keepsTheTimeOfDay: readsTheTimeOfDay);

  /// [now] is on the wall clock of the user.
  double? compute(DateTime now);
}

/// Binary floating point leaves noise in the last digits: 1,1 × 10 gives
/// 11.000000000000002, which an upward rounding would turn into 12, and 2,675 ×
/// 100 gives 267.49999999999997, which a rounding would turn into 267. Excel
/// keeps 15 significant digits; so do the functions and the comparisons.
double withFifteenSignificantDigits(double value) =>
    value == 0 || !value.isFinite
    ? value
    : double.parse(value.toStringAsPrecision(15));
