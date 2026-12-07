import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';

import 'date_functions.dart';
import 'functions.dart';

/// In the order in which the help suggests them.
///
/// The names are those of Excel in French; the aliases are those of Excel in
/// English, for whoever is used to them.
const List<FormulaFunction> standardFunctions = [
  SumFunction(),
  AverageFunction(),
  MedianFunction(),
  MinFunction(),
  MaxFunction(),
  CountFunction(),
  ModeFunction(),
  ProductFunction(),
  StandardDeviationFunction(),
  VarianceFunction(),
  RoundFunction(),
  RoundAwayFromZeroFunction(),
  RoundTowardZeroFunction(),
  CeilingFunction(),
  FloorFunction(),
  IntegerPartFunction(),
  TruncateFunction(),
  AbsFunction(),
  SignFunction(),
  ModuloFunction(),
  PowerFunction(),
  SquareRootFunction(),
  ExponentialFunction(),
  NaturalLogarithmFunction(),
  LogarithmFunction(),
  DecimalLogarithmFunction(),
  ...dateFunctions,
];

final class SumFunction extends ColumnFunction {
  const SumFunction();

  @override
  String get name => 'Somme';

  @override
  List<String> get aliases => const ['SUM'];

  @override
  String get example => 'Somme(Budget)';

  @override
  String get description => 'Additionne les nombres de la colonne.';

  @override
  double? compute(ColumnInput input) =>
      input.numbers.isEmpty ? null : _sum(input.numbers);
}

final class AverageFunction extends ColumnFunction {
  const AverageFunction();

  @override
  String get name => 'Moyenne';

  @override
  List<String> get aliases => const ['AVERAGE'];

  @override
  String get example => 'Moyenne(Budget)';

  @override
  String get description => 'Calcule la moyenne des nombres de la colonne.';

  @override
  double? compute(ColumnInput input) =>
      input.numbers.isEmpty ? null : _mean(input.numbers);
}

final class MedianFunction extends ColumnFunction {
  const MedianFunction();

  @override
  String get name => 'Médiane';

  @override
  List<String> get aliases => const ['MEDIAN'];

  @override
  String get example => 'Médiane(Budget)';

  @override
  String get description =>
      'Donne la valeur du milieu de la colonne : autant de nombres au-dessus '
      'qu\'au-dessous.';

  @override
  double? compute(ColumnInput input) {
    if (input.numbers.isEmpty) return null;
    final sorted = [...input.numbers]..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[middle]
        : (sorted[middle - 1] + sorted[middle]) / 2;
  }
}

final class MinFunction extends ColumnFunction {
  const MinFunction();

  @override
  String get name => 'Min';

  @override
  String get example => 'Min(Échéance)';

  @override
  String get description =>
      'Donne la plus petite valeur de la colonne, nombre ou date.';

  @override
  bool get acceptsDates => true;

  @override
  double? compute(ColumnInput input) =>
      input.numbers.isEmpty ? null : input.numbers.reduce(math.min);
}

final class MaxFunction extends ColumnFunction {
  const MaxFunction();

  @override
  String get name => 'Max';

  @override
  String get example => 'Max(Échéance)';

  @override
  String get description =>
      'Donne la plus grande valeur de la colonne, nombre ou date.';

  @override
  bool get acceptsDates => true;

  @override
  double? compute(ColumnInput input) =>
      input.numbers.isEmpty ? null : input.numbers.reduce(math.max);
}

/// Counts the non-empty cells, whatever the column type: NBVAL in Excel, not
/// NB, which only counts the numbers.
final class CountFunction extends ColumnFunction {
  const CountFunction();

  @override
  String get name => 'Nombre';

  @override
  List<String> get aliases => const ['NBVAL', 'COUNTA'];

  @override
  String get example => 'Nombre(Statut)';

  @override
  String get description =>
      'Compte les cases remplies de la colonne, quel que soit leur type.';

  @override
  bool get needsNumbers => false;

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(ColumnInput input) => input.filledCount.toDouble();
}

/// As in Excel: among values that come back equally often, the first one met
/// in the column; nothing when no value comes back.
final class ModeFunction extends ColumnFunction {
  const ModeFunction();

  @override
  String get name => 'Mode';

  @override
  String get example => 'Mode(Note)';

  @override
  String get description =>
      'Donne la valeur qui revient le plus souvent dans la colonne, rien si '
      'aucune ne revient.';

  @override
  double? compute(ColumnInput input) {
    // A map literal iterates in the order in which the values first appear.
    final occurrencesByValue = <double, int>{};
    for (final number in input.numbers) {
      occurrencesByValue.update(
        number,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    double? mostFrequent;
    var highestCount = 1;
    for (final MapEntry(key: value, value: count)
        in occurrencesByValue.entries) {
      if (count > highestCount) {
        mostFrequent = value;
        highestCount = count;
      }
    }
    return mostFrequent;
  }
}

final class ProductFunction extends ColumnFunction {
  const ProductFunction();

  @override
  String get name => 'Produit';

  @override
  List<String> get aliases => const ['PRODUCT'];

  @override
  String get example => 'Produit(Coefficient)';

  @override
  String get description => 'Multiplie entre eux les nombres de la colonne.';

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(ColumnInput input) => input.numbers.isEmpty
      ? null
      : input.numbers.fold<double>(1, (product, value) => product * value);
}

/// Of a sample, as ECARTYPE in Excel: divided by the count minus one.
final class StandardDeviationFunction extends ColumnFunction {
  const StandardDeviationFunction();

  @override
  String get name => 'Écartype';

  @override
  List<String> get aliases => const ['STDEV'];

  @override
  String get example => 'Écartype(Budget)';

  @override
  String get description =>
      'Mesure combien les nombres de la colonne s\'écartent de leur moyenne.';

  @override
  double? compute(ColumnInput input) {
    final variance = _sampleVariance(input.numbers);
    return variance == null ? null : math.sqrt(variance);
  }
}

/// Of a sample, as VAR in Excel: divided by the count minus one.
final class VarianceFunction extends ColumnFunction {
  const VarianceFunction();

  @override
  String get name => 'Var';

  @override
  String get example => 'Var(Budget)';

  @override
  String get description =>
      'Donne la variance des nombres de la colonne, le carré de leur '
      'écart-type.';

  /// The variance of durations is in square hours, not a duration.
  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(ColumnInput input) => _sampleVariance(input.numbers);
}

/// `Arrondi(x)` rounds to the integer, `Arrondi(x; n)` to n decimals.
final class RoundFunction extends RowFunction {
  const RoundFunction();

  @override
  String get name => 'Arrondi';

  @override
  List<String> get aliases => const ['ROUND'];

  @override
  String get example => 'Arrondi(Prix; 2)';

  @override
  String get description =>
      'Arrondit chaque valeur à l\'entier, ou au nombre de décimales donné en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo(
      'décimales',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  double? compute(double value, List<double> parameters) =>
      _roundToDecimals(value, parameters, (scaled) => scaled.roundToDouble());
}

final class RoundAwayFromZeroFunction extends RowFunction {
  const RoundAwayFromZeroFunction();

  @override
  String get name => 'Arrondi.Sup';

  @override
  List<String> get aliases => const ['ROUNDUP'];

  @override
  String get example => 'Arrondi.Sup(Prix; 2)';

  @override
  String get description =>
      'Arrondit chaque valeur en s\'éloignant de zéro, à l\'entier ou au '
      'nombre de décimales donné en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo(
      'décimales',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  double? compute(double value, List<double> parameters) => _roundToDecimals(
    value,
    parameters,
    (scaled) =>
        scaled.isNegative ? scaled.floorToDouble() : scaled.ceilToDouble(),
  );
}

final class RoundTowardZeroFunction extends RowFunction {
  const RoundTowardZeroFunction();

  @override
  String get name => 'Arrondi.Inf';

  @override
  List<String> get aliases => const ['ROUNDDOWN'];

  @override
  String get example => 'Arrondi.Inf(Prix; 2)';

  @override
  String get description =>
      'Arrondit chaque valeur en se rapprochant de zéro, à l\'entier ou au '
      'nombre de décimales donné en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo(
      'décimales',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  double? compute(double value, List<double> parameters) => _roundToDecimals(
    value,
    parameters,
    (scaled) => scaled.truncateToDouble(),
  );
}

/// Toward the larger value, also below zero: `Plafond(-2,5)` gives -2.
final class CeilingFunction extends RowFunction {
  const CeilingFunction();

  @override
  String get name => 'Plafond';

  @override
  List<String> get aliases => const ['CEILING'];

  @override
  String get example => 'Plafond(Prix; 0,05)';

  @override
  String get description =>
      'Arrondit chaque valeur vers le haut, à l\'entier ou au multiple donné '
      'en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo(
      'multiple',
      FormulaParameterType.numeric,
      optional: true,
    ),
  ];

  @override
  double? compute(double value, List<double> parameters) => _roundToMultiple(
    value,
    parameters,
    (quotient) => quotient.ceilToDouble(),
  );
}

/// Toward the smaller value, also below zero: `Plancher(-2,5)` gives -3.
final class FloorFunction extends RowFunction {
  const FloorFunction();

  @override
  String get name => 'Plancher';

  @override
  List<String> get aliases => const ['FLOOR'];

  @override
  String get example => 'Plancher(Durée; 0,25)';

  @override
  String get description =>
      'Arrondit chaque valeur vers le bas, à l\'entier ou au multiple donné '
      'en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo(
      'multiple',
      FormulaParameterType.numeric,
      optional: true,
    ),
  ];

  @override
  double? compute(double value, List<double> parameters) => _roundToMultiple(
    value,
    parameters,
    (quotient) => quotient.floorToDouble(),
  );
}

final class IntegerPartFunction extends RowFunction {
  const IntegerPartFunction();

  @override
  String get name => 'Ent';

  @override
  List<String> get aliases => const ['INT'];

  @override
  String get example => 'Ent(Note)';

  @override
  String get description =>
      'Garde la partie entière de chaque valeur, en arrondissant vers le bas : '
      '-2,5 devient -3.';

  @override
  double? compute(double value, List<double> parameters) =>
      _withFifteenSignificantDigits(value).floorToDouble();
}

/// Does the same as `Arrondi.Inf`: Excel has both names.
final class TruncateFunction extends RowFunction {
  const TruncateFunction();

  @override
  String get name => 'Tronque';

  @override
  List<String> get aliases => const ['TRUNC'];

  @override
  String get example => 'Tronque(Prix; 1)';

  @override
  String get description =>
      'Coupe les décimales de chaque valeur, toutes ou au-delà du nombre donné '
      'en second, sans arrondir.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo(
      'décimales',
      FormulaParameterType.integer,
      optional: true,
    ),
  ];

  @override
  double? compute(double value, List<double> parameters) => _roundToDecimals(
    value,
    parameters,
    (scaled) => scaled.truncateToDouble(),
  );
}

final class AbsFunction extends RowFunction {
  const AbsFunction();

  @override
  String get name => 'Abs';

  @override
  String get example => 'Abs(Écart)';

  @override
  String get description => 'Retire le signe de chaque valeur : -3 devient 3.';

  @override
  double? compute(double value, List<double> parameters) => value.abs();
}

final class SignFunction extends RowFunction {
  const SignFunction();

  @override
  String get name => 'Signe';

  @override
  List<String> get aliases => const ['SIGN'];

  @override
  String get example => 'Signe(Écart)';

  @override
  String get description =>
      'Donne -1 pour une valeur négative, 1 pour une positive et 0 pour zéro.';

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) => value.sign;
}

/// As in Excel, the remainder has the sign of the divisor: `Mod(-3; 2)` gives
/// 1. A duration stays a duration: `Mod(Durée; 24)` keeps the hours beyond
/// whole days.
final class ModuloFunction extends RowFunction {
  const ModuloFunction();

  @override
  String get name => 'Mod';

  @override
  String get example => 'Mod(Quantité; 12)';

  @override
  String get description =>
      'Donne le reste de la division de chaque valeur par le nombre donné en '
      'second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('diviseur', FormulaParameterType.numeric),
  ];

  @override
  double? compute(double value, List<double> parameters) {
    final divisor = parameters.first;
    if (divisor == 0) return null;
    final wholeQuotient = _withFifteenSignificantDigits(value / divisor)
        .floorToDouble();
    return _withFifteenSignificantDigits(value - divisor * wholeQuotient);
  }
}

final class PowerFunction extends RowFunction {
  const PowerFunction();

  @override
  String get name => 'Puissance';

  @override
  List<String> get aliases => const ['POWER'];

  @override
  String get example => 'Puissance(Côté; 2)';

  @override
  String get description =>
      'Élève chaque valeur à la puissance donnée en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('exposant', FormulaParameterType.numeric),
  ];

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  /// A negative number raised to a fractional power has no result: the engine
  /// shows nothing for it.
  @override
  double? compute(double value, List<double> parameters) =>
      _withFifteenSignificantDigits(
        math.pow(value, parameters.first).toDouble(),
      );
}

final class SquareRootFunction extends RowFunction {
  const SquareRootFunction();

  @override
  String get name => 'Racine';

  @override
  List<String> get aliases => const ['SQRT'];

  @override
  String get example => 'Racine(Surface)';

  @override
  String get description => 'Donne la racine carrée de chaque valeur positive.';

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) =>
      value < 0 ? null : math.sqrt(value);
}

final class ExponentialFunction extends RowFunction {
  const ExponentialFunction();

  @override
  String get name => 'Exp';

  @override
  String get example => 'Exp(Taux)';

  @override
  String get description =>
      'Élève le nombre e, environ 2,718, à la puissance de chaque valeur.';

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) => math.exp(value);
}

final class NaturalLogarithmFunction extends RowFunction {
  const NaturalLogarithmFunction();

  @override
  String get name => 'Ln';

  @override
  String get example => 'Ln(Population)';

  @override
  String get description =>
      'Donne le logarithme népérien, de base e, de chaque valeur positive.';

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) =>
      value <= 0 ? null : math.log(value);
}

/// In base 10 unless a base is given, as in Excel.
final class LogarithmFunction extends RowFunction {
  const LogarithmFunction();

  @override
  String get name => 'Log';

  @override
  String get example => 'Log(Population; 2)';

  @override
  String get description =>
      'Donne le logarithme de chaque valeur positive, en base 10 ou dans la '
      'base donnée en second.';

  @override
  List<FormulaParameterInfo> get parametersAfterValue => const [
    FormulaParameterInfo('base', FormulaParameterType.numeric, optional: true),
  ];

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) {
    final base = parameters.isEmpty ? 10.0 : parameters.first;
    if (value <= 0 || base <= 0 || base == 1) return null;
    return _withFifteenSignificantDigits(math.log(value) / math.log(base));
  }
}

final class DecimalLogarithmFunction extends RowFunction {
  const DecimalLogarithmFunction();

  @override
  String get name => 'Log10';

  @override
  String get example => 'Log10(Population)';

  @override
  String get description =>
      'Donne le logarithme décimal de chaque valeur positive : 1000 donne 3.';

  @override
  FormulaUnit unitFor(FormulaUnit unit) => FormulaUnit.number;

  @override
  double? compute(double value, List<double> parameters) => value <= 0
      ? null
      : _withFifteenSignificantDigits(math.log(value) / math.ln10);
}

double _sum(List<double> numbers) =>
    numbers.fold<double>(0, (sum, value) => sum + value);

double _mean(List<double> numbers) => _sum(numbers) / numbers.length;

/// Of a sample: `null` below two values.
double? _sampleVariance(List<double> numbers) {
  if (numbers.length < 2) return null;
  final mean = _mean(numbers);
  final squaredDeviations = numbers.fold<double>(
    0,
    (sum, value) => sum + (value - mean) * (value - mean),
  );
  return squaredDeviations / (numbers.length - 1);
}

/// The number of decimals is the optional parameter, an integer from 0 to 6.
double _roundToDecimals(
  double value,
  List<double> parameters,
  double Function(double scaled) roundScaled,
) {
  final decimals = parameters.isEmpty
      ? 0
      : parameters.first.round().clamp(0, 6);
  final factor = math.pow(10, decimals).toDouble();
  return roundScaled(_withFifteenSignificantDigits(value * factor)) / factor;
}

/// The multiple is the optional parameter, 1 by default; its sign does not
/// count, and a multiple of zero gives zero, as in Excel.
double _roundToMultiple(
  double value,
  List<double> parameters,
  double Function(double quotient) roundQuotient,
) {
  final multiple = parameters.isEmpty ? 1.0 : parameters.first.abs();
  if (multiple == 0) return 0;
  final quotient = _withFifteenSignificantDigits(value / multiple);
  return _withFifteenSignificantDigits(roundQuotient(quotient) * multiple);
}

/// Binary floating point leaves noise in the last digits: 1,1 × 10 gives
/// 11.000000000000002, which an upward rounding would turn into 12, and 2,675 ×
/// 100 gives 267.49999999999997, which a rounding would turn into 267. Excel
/// keeps 15 significant digits; so does this.
double _withFifteenSignificantDigits(double value) =>
    value == 0 || !value.isFinite
    ? value
    : double.parse(value.toStringAsPrecision(15));
