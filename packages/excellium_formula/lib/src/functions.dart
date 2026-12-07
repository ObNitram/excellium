import 'package:excellium_core/excellium_core.dart';

/// To add a function, write a subclass of [ColumnFunction] (one value for a
/// whole column) or [RowFunction] (one value per row), then add it to the list
/// given to the engine (see `standardFunctions`). Nothing else has to change:
/// parsing, errors and input help rely on this description.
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

  FormulaFunctionInfo get info => FormulaFunctionInfo(
    name: name,
    kind: kind,
    example: example,
    description: description,
    signature: signature,
  );
}

final class ColumnInput {
  const ColumnInput({required this.numbers, required this.filledCount});

  /// Without the empty cells.
  final List<double> numbers;

  /// Numeric or not.
  final int filledCount;
}

/// Reduces a whole column to a single value (`Somme`, `Moyenne`…). When called
/// with several columns, gives one result per column.
abstract base class ColumnFunction extends FormulaFunction {
  const ColumnFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.column;

  /// False for a function that also accepts non-numeric columns, such as a
  /// count.
  bool get needsNumbers => true;

  /// True if the function makes sense on dates (a minimum, a maximum).
  bool get acceptsDates => false;

  @override
  List<FormulaParameterInfo> get signature => [
    FormulaParameterInfo(
      'colonne',
      !needsNumbers
          ? FormulaParameterType.anyType
          : acceptsDates
          ? FormulaParameterType.numericOrDate
          : FormulaParameterType.numeric,
      repeatable: true,
    ),
  ];

  FormulaUnit unitFor(FormulaUnit unit) => unit;

  /// Returns `null` if there is nothing to compute.
  double? compute(ColumnInput input);
}

/// Transforms each value (`Arrondi`, `Abs`…).
///
/// Its first argument is the value; the following ones are parameters, plain
/// numbers (the number of decimals of a rounding).
abstract base class RowFunction extends FormulaFunction {
  const RowFunction();

  @override
  FormulaFunctionKind get kind => FormulaFunctionKind.row;

  /// The parameters after the value, plain numbers; the optional ones come
  /// last.
  List<FormulaParameterInfo> get parametersAfterValue => const [];

  int get minParameters =>
      parametersAfterValue.where((parameter) => !parameter.optional).length;
  int get maxParameters => parametersAfterValue.length;

  @override
  List<FormulaParameterInfo> get signature => [
    const FormulaParameterInfo('valeur', FormulaParameterType.numeric),
    ...parametersAfterValue,
  ];

  /// A rounding keeps the unit of the value (a duration stays a duration); a
  /// square root or a logarithm gives a plain number.
  FormulaUnit unitFor(FormulaUnit unit) => unit;

  /// Returns `null` when the value has no result, such as the square root of a
  /// negative number.
  double? compute(double value, List<double> parameters);
}
