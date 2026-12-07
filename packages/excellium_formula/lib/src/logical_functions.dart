import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';
import 'standard_functions.dart';

/// Conditions: their arguments are comparisons (`Statut = "Fait"`), checkboxes
/// or numbers, true when they are not zero. An empty value only equals another
/// empty value: `Statut <> "Fait"` holds for a row without status.
const List<FormulaFunction> logicalFunctions = [
  IfFunction(),
  IfsFunction(),
  AndFunction(),
  OrFunction(),
  XorFunction(),
  NotFunction(),
  TrueFunction(),
  FalseFunction(),
  IsBlankFunction(),
  ChooseFunction(),
  SumIfFunction(),
  AverageIfFunction(),
  CountIfFunction(),
  MaxIfFunction(),
  MinIfFunction(),
];

const _condition = FormulaParameterInfo(
  'condition',
  FormulaParameterType.condition,
);

const _repeatedCondition = FormulaParameterInfo(
  'condition',
  FormulaParameterType.condition,
  repeatable: true,
);

double _truth(bool holds) => holds ? 1 : 0;

/// Without a third value, a false condition gives an empty cell, not `FAUX` as
/// in Excel.
final class IfFunction extends LogicalFunction {
  const IfFunction();

  @override
  String get name => 'Si';

  @override
  List<String> get aliases => const ['IF'];

  @override
  String get example => 'Si(Avancement = 100; Budget; 0)';

  @override
  String get description =>
      'Donne la deuxième valeur si la condition est vraie, la troisième sinon '
      '(rien sans elle).';

  @override
  List<FormulaParameterInfo> get signature => const [
    _condition,
    FormulaParameterInfo('si vrai', FormulaParameterType.numericOrDate),
    FormulaParameterInfo(
      'si faux',
      FormulaParameterType.numericOrDate,
      optional: true,
    ),
  ];

  @override
  FormulaUnit? get unit => null;

  @override
  double? compute(List<double?> arguments) => arguments[0] != 0
      ? arguments[1]
      : (arguments.length > 2 ? arguments[2] : null);
}

final class IfsFunction extends LogicalFunction {
  const IfsFunction();

  @override
  String get name => 'Si.Conditions';

  @override
  List<String> get aliases => const ['IFS'];

  @override
  String get example =>
      'Si.Conditions(Avancement = 100; 3; Avancement >= 50; 2; Vrai(); 1)';

  @override
  String get description =>
      'Donne la valeur qui suit la première condition vraie, les conditions et '
      'les valeurs allant par paires (rien si aucune n\'est vraie).';

  @override
  List<FormulaParameterInfo> get signature => const [
    _condition,
    FormulaParameterInfo(
      'valeur',
      FormulaParameterType.numericOrDate,
      repeatable: true,
    ),
  ];

  @override
  int get repeatedParameterCount => 2;

  @override
  FormulaUnit? get unit => null;

  @override
  double? compute(List<double?> arguments) {
    for (var index = 0; index < arguments.length; index += 2) {
      if (arguments[index] != 0) return arguments[index + 1];
    }
    return null;
  }
}

final class AndFunction extends LogicalFunction {
  const AndFunction();

  @override
  String get name => 'Et';

  @override
  List<String> get aliases => const ['AND'];

  @override
  String get example => 'Et(Validé; Budget > 1000)';

  @override
  String get description => 'Vrai si toutes les conditions sont vraies.';

  @override
  List<FormulaParameterInfo> get signature => const [_repeatedCondition];

  @override
  double? compute(List<double?> arguments) =>
      _truth(arguments.every((condition) => condition != 0));
}

final class OrFunction extends LogicalFunction {
  const OrFunction();

  @override
  String get name => 'Ou';

  @override
  List<String> get aliases => const ['OR'];

  @override
  String get example => 'Ou(Statut = "Fait"; Validé)';

  @override
  String get description => 'Vrai si au moins une des conditions est vraie.';

  @override
  List<FormulaParameterInfo> get signature => const [_repeatedCondition];

  @override
  double? compute(List<double?> arguments) =>
      _truth(arguments.any((condition) => condition != 0));
}

final class XorFunction extends LogicalFunction {
  const XorFunction();

  @override
  String get name => 'Oux';

  @override
  List<String> get aliases => const ['XOR'];

  @override
  String get example => 'Oux(Validé; Statut = "Fait")';

  @override
  String get description =>
      'Vrai si un nombre impair des conditions sont vraies : pour deux, si '
      'une seule l\'est.';

  @override
  List<FormulaParameterInfo> get signature => const [_repeatedCondition];

  @override
  double? compute(List<double?> arguments) =>
      _truth(arguments.where((condition) => condition != 0).length.isOdd);
}

final class NotFunction extends LogicalFunction {
  const NotFunction();

  @override
  String get name => 'Non';

  @override
  List<String> get aliases => const ['NOT'];

  @override
  String get example => 'Non(Validé)';

  @override
  String get description => 'Vrai si la condition est fausse, et inversement.';

  @override
  List<FormulaParameterInfo> get signature => const [_condition];

  @override
  double? compute(List<double?> arguments) => _truth(arguments.single == 0);
}

final class TrueFunction extends ValueFunction {
  const TrueFunction();

  @override
  String get name => 'Vrai';

  @override
  List<String> get aliases => const ['TRUE'];

  @override
  String get example => 'Vrai()';

  @override
  String get description =>
      'Donne Vrai : la dernière condition de Si.Conditions, qui vaut pour '
      'tous les autres cas.';

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double? compute(DateTime now) => 1;
}

final class FalseFunction extends ValueFunction {
  const FalseFunction();

  @override
  String get name => 'Faux';

  @override
  List<String> get aliases => const ['FALSE'];

  @override
  String get example => 'Faux()';

  @override
  String get description => 'Donne Faux.';

  @override
  FormulaUnit get unit => FormulaUnit.boolean;

  @override
  double? compute(DateTime now) => 0;
}

/// A checkbox is never empty: an unchecked box is false, not empty.
final class IsBlankFunction extends LogicalFunction {
  const IsBlankFunction();

  @override
  String get name => 'Estvide';

  @override
  List<String> get aliases => const ['ISBLANK'];

  @override
  String get example => 'Estvide(Échéance)';

  @override
  String get description => 'Vrai si la case est vide, quel que soit son type.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('valeur', FormulaParameterType.anyType),
  ];

  @override
  double? compute(List<double?> arguments) => _truth(arguments.single == null);
}

final class ChooseFunction extends LogicalFunction {
  const ChooseFunction();

  @override
  String get name => 'Choisir';

  @override
  List<String> get aliases => const ['CHOOSE'];

  @override
  String get example => 'Choisir(Priorité; 1h; 4h; 1j)';

  @override
  String get description =>
      'Donne la valeur dont le rang est le premier argument : la première '
      'pour 1, la deuxième pour 2 (rien hors de la liste).';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('rang', FormulaParameterType.integer),
    FormulaParameterInfo(
      'valeur',
      FormulaParameterType.numericOrDate,
      repeatable: true,
    ),
  ];

  @override
  FormulaUnit? get unit => null;

  @override
  double? compute(List<double?> arguments) {
    final rank = arguments.first?.truncate();
    if (rank == null || rank < 1 || rank >= arguments.length) return null;
    return arguments[rank];
  }
}

final class SumIfFunction extends ConditionalColumnFunction {
  const SumIfFunction();

  @override
  String get name => 'Somme.Si';

  @override
  List<String> get aliases => const ['Somme.Si.Ens', 'SUMIF', 'SUMIFS'];

  @override
  String get example => 'Somme.Si(Budget; Statut = "Fait")';

  @override
  String get description =>
      'Additionne les nombres de la colonne sur les lignes qui remplissent '
      'toutes les conditions.';

  @override
  ColumnFunction get reduction => const SumFunction();
}

final class AverageIfFunction extends ConditionalColumnFunction {
  const AverageIfFunction();

  @override
  String get name => 'Moyenne.Si';

  @override
  List<String> get aliases => const [
    'Moyenne.Si.Ens',
    'AVERAGEIF',
    'AVERAGEIFS',
  ];

  @override
  String get example => 'Moyenne.Si(Budget; Validé)';

  @override
  String get description =>
      'Calcule la moyenne des nombres de la colonne sur les lignes qui '
      'remplissent toutes les conditions.';

  @override
  ColumnFunction get reduction => const AverageFunction();
}

final class CountIfFunction extends ConditionalColumnFunction {
  const CountIfFunction();

  @override
  String get name => 'Nombre.Si';

  @override
  List<String> get aliases => const [
    'Nb.Si',
    'Nombre.Si.Ens',
    'Nb.Si.Ens',
    'COUNTIF',
    'COUNTIFS',
  ];

  @override
  String get example => 'Nombre.Si(Statut = "Fait"; Validé)';

  @override
  String get description =>
      'Compte les lignes qui remplissent toutes les conditions.';

  @override
  bool get countsRows => true;

  @override
  ColumnFunction get reduction => const CountFunction();
}

final class MaxIfFunction extends ConditionalColumnFunction {
  const MaxIfFunction();

  @override
  String get name => 'Max.Si';

  @override
  List<String> get aliases => const ['Max.Si.Ens', 'MAXIFS'];

  @override
  String get example => 'Max.Si(Échéance; Statut <> "Fait")';

  @override
  String get description =>
      'Donne la plus grande valeur de la colonne, nombre ou date, sur les '
      'lignes qui remplissent toutes les conditions.';

  @override
  ColumnFunction get reduction => const MaxFunction();
}

final class MinIfFunction extends ConditionalColumnFunction {
  const MinIfFunction();

  @override
  String get name => 'Min.Si';

  @override
  List<String> get aliases => const ['Min.Si.Ens', 'MINIFS'];

  @override
  String get example => 'Min.Si(Échéance; Statut <> "Fait")';

  @override
  String get description =>
      'Donne la plus petite valeur de la colonne, nombre ou date, sur les '
      'lignes qui remplissent toutes les conditions.';

  @override
  ColumnFunction get reduction => const MinFunction();
}
