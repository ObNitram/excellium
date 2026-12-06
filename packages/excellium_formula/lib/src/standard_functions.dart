import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';

/// In the order in which the help suggests them.
const List<FormulaFunction> standardFunctions = [
  SumFunction(),
  AverageFunction(),
  MinFunction(),
  MaxFunction(),
  CountFunction(),
  RoundFunction(),
  AbsFunction(),
];

final class SumFunction extends ColumnFunction {
  const SumFunction();

  @override
  String get name => 'Somme';

  @override
  String get example => 'Somme(Budget)';

  @override
  String get description => 'Additionne les nombres de la colonne.';

  @override
  double? compute(ColumnInput input) => input.numbers.isEmpty
      ? null
      : input.numbers.fold<double>(0, (sum, value) => sum + value);
}

final class AverageFunction extends ColumnFunction {
  const AverageFunction();

  @override
  String get name => 'Moyenne';

  @override
  String get example => 'Moyenne(Budget)';

  @override
  String get description => 'Calcule la moyenne des nombres de la colonne.';

  @override
  double? compute(ColumnInput input) => input.numbers.isEmpty
      ? null
      : input.numbers.fold<double>(0, (sum, value) => sum + value) /
            input.numbers.length;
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

/// Counts the non-empty cells, whatever the column type.
final class CountFunction extends ColumnFunction {
  const CountFunction();

  @override
  String get name => 'Nombre';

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

/// `Arrondi(x)` rounds to the integer, `Arrondi(x; n)` to n decimals.
final class RoundFunction extends RowFunction {
  const RoundFunction();

  @override
  String get name => 'Arrondi';

  @override
  String get example => 'Arrondi(Prix; 2)';

  @override
  String get description =>
      'Arrondit chaque valeur à l\'entier, ou au nombre de décimales donné en second.';

  @override
  int get maxParameters => 1;

  @override
  double? compute(double value, List<double> parameters) {
    final digits = parameters.isEmpty
        ? 0
        : parameters.first.round().clamp(0, 6);
    final factor = math.pow(10, digits);
    return (value * factor).roundToDouble() / factor;
  }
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
