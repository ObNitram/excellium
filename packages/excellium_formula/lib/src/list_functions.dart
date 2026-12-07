import 'package:excellium_core/excellium_core.dart';

import 'functions.dart';

/// The functions that read the values a cell holds together: the categories
/// of a Several categories column, the rows linked to a row.
const List<FormulaFunction> listFunctions = [ElementCountFunction()];

final class ElementCountFunction extends TextFunction {
  const ElementCountFunction();

  @override
  String get name => 'Nombre.Éléments';

  @override
  String get example => 'Nombre.Éléments(Étiquettes)';

  @override
  String get description =>
      'Compte les éléments de chaque case : ses catégories, ou ses lignes '
      'liées (Nombre.Éléments(Projets)) ; une autre valeur compte pour un, '
      'une case vide pour zéro.';

  @override
  List<FormulaParameterInfo> get signature => const [
    FormulaParameterInfo('liste', FormulaParameterType.anyType),
  ];

  @override
  FormulaUnit get unit => FormulaUnit.number;

  @override
  double compute(List<Object?> arguments) => switch (arguments.single) {
    null => 0,
    List(:final length) => length.toDouble(),
    _ => 1,
  };
}
