import 'package:excellium_app/features/editing/formula_suggestions.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the formula field suggests and writes: the name being typed, the
/// suggestions for it, and what accepting one or choosing from a list writes.
void main() {
  /// The caret is where `|` is; `|` is not part of the text.
  TextEditingValue typed(String textWithCaret) {
    final caret = textWithCaret.indexOf('|');
    return TextEditingValue(
      text: textWithCaret.replaceFirst('|', ''),
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  /// The text with `|` at the caret.
  String shown(TextEditingValue value) =>
      value.text.replaceRange(value.selection.baseOffset, null, '|') +
      value.text.substring(value.selection.baseOffset);

  NameBeingTyped? nameIn(String textWithCaret, {bool calc = false}) =>
      nameBeingTyped(typed(textWithCaret), afterCalcPrefix: calc);

  ColumnDef column(
    String name,
    int position, {
    ColumnType type = ColumnType.number,
  }) => ColumnDef(
    id: ColumnId('colonne-$position'),
    sheetId: const SheetId('feuille'),
    position: position,
    name: name,
    type: type,
  );

  final columns = [
    column('Budget', 0),
    column('Date de fin', 1, type: ColumnType.date),
    column('Dépenses', 2),
    column('Échéance', 3, type: ColumnType.date),
    // Without a name: cited by its letter, E.
    column('', 4),
    column('Statut', 5, type: ColumnType.singleCategory),
  ];
  final functions = ExcelliumFormulaEngine().functions;

  List<String> suggestedFor(String textWithCaret) => [
    for (final suggestion in formulaSuggestions(
      nameIn(textWithCaret)!,
      functions: functions,
      columns: columns,
    ))
      suggestion.label,
  ];

  group('le nom en cours de saisie', () {
    test('les lettres juste avant le curseur, et le reste du mot après', () {
      expect(nameIn('Somme(Bu|'), (
        start: 6,
        end: 8,
        prefix: 'Bu',
        inBrackets: false,
      ));
      expect(nameIn('Bu|dget × 2'), (
        start: 0,
        end: 6,
        prefix: 'Bu',
        inBrackets: false,
      ));
      expect(nameIn('Arrondi(Prix; Éch|'), (
        start: 14,
        end: 17,
        prefix: 'Éch',
        inBrackets: false,
      ));
    });

    test('ni un nombre, ni un vide, ni une sélection', () {
      expect(nameIn('Prix × 2|'), isNull);
      expect(nameIn('Somme(|'), isNull);
      expect(nameIn('Budget |'), isNull);
      expect(
        nameBeingTyped(
          const TextEditingValue(
            text: 'Budget',
            selection: TextSelection(baseOffset: 0, extentOffset: 3),
          ),
          afterCalcPrefix: false,
        ),
        isNull,
      );
    });

    test('après un crochet ouvrant, tout ce qui suit, espaces compris', () {
      expect(nameIn('Max([Date d|'), (
        start: 4,
        end: 11,
        prefix: 'Date d',
        inBrackets: true,
      ));
      // The closing bracket is part of what a suggestion replaces.
      expect(nameIn('[Date d|e fin] + 1'), (
        start: 0,
        end: 13,
        prefix: 'Date d',
        inBrackets: true,
      ));
      expect(nameIn('Somme([|'), (
        start: 6,
        end: 7,
        prefix: '',
        inBrackets: true,
      ));
      // A bracket already closed does not count.
      expect(nameIn('[Date de fin] + Bu|'), (
        start: 16,
        end: 18,
        prefix: 'Bu',
        inBrackets: false,
      ));
    });

    test('dans une case de calcul, seulement après le « = »', () {
      expect(nameIn('Total|', calc: true), isNull);
      expect(nameIn('=|', calc: true), isNull);
      expect(nameIn('=So|', calc: true), (
        start: 1,
        end: 3,
        prefix: 'So',
        inBrackets: false,
      ));
      expect(nameIn('  =So|', calc: true)?.prefix, 'So');
    });
  });

  group('les suggestions', () {
    test('les fonctions d\'abord, majuscules et accents ignorés', () {
      expect(suggestedFor('so|'), ['Somme', 'Somme.Si']);
      expect(suggestedFor('M|'), [
        'Moyenne',
        'Médiane',
        'Min',
        'Max',
        'Mode',
        'Mod',
        'Max.Ligne',
        'Min.Ligne',
        'Mois',
        'Minute',
        'Mois.Décaler',
        'Maintenant',
        'Moyenne.Si',
        'Max.Si',
        'Min.Si',
        'Majuscule',
        'Minuscule',
      ]);
      expect(suggestedFor('ARR|'), ['Arrondi', 'Arrondi.Sup', 'Arrondi.Inf']);
      expect(suggestedFor('A|'), [
        'Arrondi',
        'Arrondi.Sup',
        'Arrondi.Inf',
        'Abs',
        'Année',
        'Aujourdhui',
      ]);
    });

    test('puis les colonnes qui commencent par le nom, puis celles dont un '
        'mot commence par lui', () {
      expect(suggestedFor('ech|'), ['Échéance']);
      expect(suggestedFor('fin|'), ['Fin.Mois', 'Fin', '[Date de fin]']);
      expect(suggestedFor('de|'), ['Début', 'Dépenses', '[Date de fin]']);
    });

    test('une colonne sans nom se trouve par sa lettre', () {
      expect(suggestedFor('e|'), [
        'Écartype',
        'Ent',
        'Exp',
        'Et',
        'Estvide',
        'Exact',
        'Esttexte',
        'Estnum',
        'Échéance',
        'E',
      ]);
    });

    test('après un crochet, seulement les colonnes nommées', () {
      expect(suggestedFor('[s|'), ['Statut']);
      expect(suggestedFor('[|'), [
        'Budget',
        '[Date de fin]',
        'Dépenses',
        'Échéance',
        'Statut',
      ]);
    });

    test('rien quand aucun nom ne correspond', () {
      expect(suggestedFor('zz|'), isEmpty);
    });
  });

  group('après un chemin et un point', () {
    final linkedColumns = [
      column('Nom', 0, type: ColumnType.text),
      column('Salaire', 1),
      column("Date d'entrée", 2, type: ColumnType.date),
    ];

    /// `Responsable` leads to the linked sheet, nothing else does.
    List<ColumnDef>? columnsAfter(List<String> path) =>
        path.length == 1 && normalizeFormulaName(path.single) == 'responsable'
        ? linkedColumns
        : null;

    ({NameBeingTyped name, List<FormulaSuggestion> suggestions})? atCaret(
      String textWithCaret,
    ) => suggestionsAtCaret(
      typed(textWithCaret),
      afterCalcPrefix: false,
      functions: functions,
      columns: columns,
      columnsAfterPath: columnsAfter,
    );

    List<String> suggestedAfterDot(String textWithCaret) => [
      for (final suggestion
          in atCaret(textWithCaret)?.suggestions ?? <FormulaSuggestion>[])
        suggestion.label,
    ];

    test('le nom tapé après le point, et les noms écrits avant', () {
      void expectAfterPath(
        String textWithCaret,
        List<String> path,
        NameBeingTyped name,
      ) {
        final found = nameAfterPath(
          typed(textWithCaret),
          afterCalcPrefix: false,
        );
        expect(found?.path, path, reason: textWithCaret);
        expect(found?.name, name, reason: textWithCaret);
      }

      expectAfterPath(
        'Somme(Responsable.Sa|',
        ['Responsable'],
        (start: 18, end: 20, prefix: 'Sa', inBrackets: false),
      );
      expectAfterPath(
        'Responsable.Équipe.N|om + 1',
        ['Responsable', 'Équipe'],
        (start: 19, end: 22, prefix: 'N', inBrackets: false),
      );
      expectAfterPath(
        'Responsable.|',
        ['Responsable'],
        (start: 12, end: 12, prefix: '', inBrackets: false),
      );
      expectAfterPath(
        '[Chef de projet].[Da|',
        ['Chef de projet'],
        (start: 17, end: 20, prefix: 'Da', inBrackets: true),
      );
    });

    test('pas sans point, ni après un nombre ou dans un texte', () {
      for (final text in [
        'Somme(Sa|',
        '1.5|',
        '(Prix).S|',
        '"Responsable.S|',
      ]) {
        expect(
          nameAfterPath(typed(text), afterCalcPrefix: false),
          isNull,
          reason: text,
        );
      }
    });

    test('propose les colonnes de la feuille atteinte, sans les fonctions', () {
      expect(suggestedAfterDot('Responsable.|'), [
        'Nom',
        'Salaire',
        "[Date d'entrée]",
      ]);
      expect(suggestedAfterDot('Somme(responsable.sa|'), ['Salaire']);
      expect(suggestedAfterDot('Responsable.[d|'), ["[Date d'entrée]"]);
      expect(suggestedAfterDot('Responsable.zz|'), isEmpty);
    });

    test('un nom de fonction à point reste proposé quand le chemin ne mène '
        'à aucune feuille', () {
      expect(suggestedAfterDot('Arrondi.S|'), ['Arrondi.Sup']);
    });

    test('accepter remplace seulement le nom après le point', () {
      String acceptedAfterDot(String textWithCaret, String label) {
        final (:name, :suggestions) = atCaret(textWithCaret)!;
        return shown(
          acceptFormulaSuggestion(
            typed(textWithCaret),
            name,
            suggestions.firstWhere((suggestion) => suggestion.label == label),
          ),
        );
      }

      expect(
        acceptedAfterDot('Somme(Responsable.Sa|', 'Salaire'),
        'Somme(Responsable.Salaire|',
      );
      expect(
        acceptedAfterDot('Responsable.d|', "[Date d'entrée]"),
        "Responsable.[Date d'entrée]|",
      );
      expect(
        acceptedAfterDot('Responsable.[Da|] + 1', "[Date d'entrée]"),
        "Responsable.[Date d'entrée]| + 1",
      );
    });
  });

  group('accepter une suggestion', () {
    String accepted(String textWithCaret, FormulaSuggestion suggestion) =>
        shown(
          acceptFormulaSuggestion(
            typed(textWithCaret),
            nameIn(textWithCaret)!,
            suggestion,
          ),
        );

    final sum = FunctionSuggestion(
      functions.firstWhere((function) => function.name == 'Somme'),
    );

    test('une fonction vient avec sa parenthèse ouvrante', () {
      expect(accepted('So|', sum), 'Somme(|');
      expect(accepted('Budget + so|', sum), 'Budget + Somme(|');
    });

    test(
      'le mot entier est remplacé, et une parenthèse déjà là est gardée',
      () {
        expect(accepted('So|mme(Budget)', sum), 'Somme(|Budget)');
        expect(accepted('Sa|lut', sum), 'Somme(|');
      },
    );

    test('une colonne est écrite comme une formule la cite', () {
      expect(
        accepted('Somme(Bu|', ColumnSuggestion(columns[0])),
        'Somme(Budget|',
      );
      expect(accepted('fi|', ColumnSuggestion(columns[1])), '[Date de fin]|');
      expect(
        accepted('Max([Date d|e f] + 1', ColumnSuggestion(columns[1])),
        'Max([Date de fin]| + 1',
      );
      expect(accepted('e|', ColumnSuggestion(columns[4])), 'E|');
    });
  });

  group('insérer depuis la liste des fonctions ou des colonnes', () {
    String inserted(String textWithCaret, String text, {bool calc = false}) =>
        shown(insertIntoFormula(typed(textWithCaret), text, inCalcCell: calc));

    test('au curseur, sans espace après un opérateur ou une parenthèse', () {
      expect(inserted('Budget + |', 'Somme('), 'Budget + Somme(|');
      expect(inserted('Somme(|)', 'Budget'), 'Somme(Budget|)');
      expect(inserted('|', 'Somme('), 'Somme(|');
    });

    test('séparé par une espace d\'un nom écrit juste avant', () {
      expect(inserted('Budget|', 'Arrondi('), 'Budget Arrondi(|');
      expect(inserted('Somme(Budget)|', 'Abs('), 'Somme(Budget) Abs(|');
      expect(inserted('[Date de fin]|', 'Abs('), '[Date de fin] Abs(|');
    });

    test('à la place de la sélection', () {
      expect(
        shown(
          insertIntoFormula(
            const TextEditingValue(
              text: 'Budget × Prix',
              selection: TextSelection(baseOffset: 9, extentOffset: 13),
            ),
            'Dépenses',
            inCalcCell: false,
          ),
        ),
        'Budget × Dépenses|',
      );
    });

    test('à la fin quand le champ n\'a pas de curseur', () {
      expect(
        shown(
          insertIntoFormula(
            const TextEditingValue(text: 'Budget + '),
            'Somme(',
            inCalcCell: false,
          ),
        ),
        'Budget + Somme(|',
      );
    });

    test('une case de calcul vide reçoit aussi son « = »', () {
      expect(inserted('|', 'Somme(', calc: true), '=Somme(|');
      expect(inserted('  |', 'Budget', calc: true), '=Budget|');
      expect(inserted('=|', 'Somme(', calc: true), '=Somme(|');
    });
  });
}
