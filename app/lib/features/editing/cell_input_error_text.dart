import 'package:excellium_core/excellium_core.dart';

import '../grid/quantity_unit_ui.dart';

/// What to type instead of a text that does not read as a value of the type of
/// the column. [quantityUnit] is the unit of a Quantity column.
String cellInputErrorText(CellInputError error, QuantityUnit? quantityUnit) =>
    switch ((error, quantityUnit)) {
      (CellInputError.notANumber, _) || (CellInputError.notAQuantity, null) =>
        'Saisissez un nombre, par exemple 12,5.',
      (CellInputError.notAQuantity, final unit?)
          when !unit.convertsTo(unit.anotherOfItsDimension) =>
        'Saisissez un nombre de ${unit.symbol}, par exemple 12.',
      (CellInputError.notAQuantity, final unit?) =>
        'Saisissez un nombre, seul ou suivi d\'une unité '
            '${unit.dimension.unitOfPhrase}, par exemple 12,5 ou '
            '3 ${unit.anotherOfItsDimension.symbol}.',
      (CellInputError.unitOfAnotherDimension, final unit?) =>
        'Cette unité n\'est pas une unité ${unit.dimension.unitOfPhrase} : '
            'la colonne est en ${unit.symbol}.',
      (CellInputError.unconvertibleUnit, final unit?) =>
        'Les unités ${unit.dimension.unitOfPhrase} ne se convertissent pas '
            'entre elles : saisissez le nombre de ${unit.symbol} seul.',
      (CellInputError.unitOfAnotherDimension, null) ||
      (CellInputError.unconvertibleUnit, null) ||
      (CellInputError.quantityUnitNotChosen, _) =>
        'La colonne n\'a pas encore d\'unité : choisissez-la, ou saisissez '
            'le nombre seul.',
      (CellInputError.notADate, _) =>
        'Saisissez une date, par exemple 04/12/2026.',
      (CellInputError.notAnEvent, _) =>
        'Saisissez un jour, deux jours ou des heures, par exemple '
            '04/12/2026 – 06/12/2026 ou 04/12/2026 9:00 – 11:30.',
      (CellInputError.eventEndsBeforeStart, _) =>
        'La fin de l\'événement précède son début.',
      (CellInputError.notADuration, _) =>
        'Saisissez une durée, par exemple 1 j 2 h 30 min, 90 min ou 1:30.',
      (CellInputError.notABoolean, _) => 'Saisissez vrai ou faux.',
      (CellInputError.notTypable, _) => 'Ce type ne se saisit pas au clavier.',
    };
