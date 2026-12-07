import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// A sheet of three tasks. Each has at most one manager (`Responsable`, a
/// Reference column to the people), and the projects that point to it
/// (`Projets`): Site and Appli for the first, Logo for the second, none for
/// the third.
final class _Scope implements FormulaScope {
  static final Map<String, FormulaOperand> _columns = {
    'etiquettes': const FormulaLabels(
      [true, true, false],
      name: 'Étiquettes',
      elements: [
        ['Design', 'Urgent'],
        ['Urgent'],
        [],
      ],
    ),
    'statut': const FormulaLabels([true, false, true], name: 'Statut'),
    'valide': const FormulaSeries(
      [1, 0, 1],
      unit: FormulaUnit.boolean,
      name: 'Validé',
    ),
  };

  static const _managers = [
    [0],
    [1],
    <int>[],
  ];

  static const _projects = [
    [0, 1],
    [2],
    <int>[],
  ];

  static final Map<String, FormulaOperand> _paths = {
    'responsable.salaire': const FormulaLinks(
      _managers,
      FormulaSeries([3000, 2500], name: 'Salaire'),
      atMostOne: true,
      name: 'Responsable.Salaire',
    ),
    'responsable.nom': const FormulaLinks(
      _managers,
      FormulaTexts(['Alice', 'Bob'], name: 'Nom'),
      atMostOne: true,
      name: 'Responsable.Nom',
    ),
    "chef de projet.date d'entree": const FormulaLinks(
      _managers,
      FormulaSeries([20000, 20100], unit: FormulaUnit.date, name: 'Entrée'),
      atMostOne: true,
      name: "Chef de projet.Date d'entrée",
    ),
    'projets': const FormulaLinks(
      _projects,
      FormulaTexts(['Site', 'Appli', 'Logo'], name: 'Projets'),
      atMostOne: false,
      name: 'Projets',
    ),
    'projets.budget': const FormulaLinks(
      _projects,
      FormulaSeries([100, 200, 50], name: 'Budget'),
      atMostOne: false,
      name: 'Projets.Budget',
    ),
    'statut.nom': const FormulaUnresolved(
      FormulaError(FormulaErrorCode.notAReference, 'Statut'),
    ),
  };

  @override
  FormulaOperand? column(String name) => _columns[normalizeFormulaName(name)];

  @override
  FormulaOperand? linked(List<String> path) =>
      _paths[path.map(normalizeFormulaName).join('.')];

  @override
  DateTime get now => DateTime(2026, 12, 7);

  @override
  DateTime get nowWithTheTimeOfDay => now;

  @override
  int get rowCount => 3;
}

void main() {
  final engine = ExcelliumFormulaEngine();
  final scope = _Scope();

  FormulaOutcome run(String source) => engine.evaluate(source, scope);

  List<double?> column(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaColumn>(), reason: '$source → $outcome');
    return (outcome as FormulaColumn).values;
  }

  List<String?> texts(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaTextColumn>(), reason: '$source → $outcome');
    return (outcome as FormulaTextColumn).texts;
  }

  FormulaError error(String source) {
    final outcome = run(source);
    expect(outcome, isA<FormulaFailure>(), reason: '$source → $outcome');
    return (outcome as FormulaFailure).error;
  }

  group('une seule ligne liée', () {
    test('un chemin donne la valeur de la ligne liée, vide sans elle', () {
      expect(column('Responsable.Salaire'), [3000, 2500, null]);
      expect(column('Responsable.Salaire × 2'), [6000, 5000, null]);
      expect(texts('Responsable.Nom & " !"'), ['Alice !', 'Bob !', ' !']);
    });

    test('des noms entre crochets se suivent aussi', () {
      final outcome = run("[Chef de projet].[Date d'entrée] + 1");
      expect(outcome, isA<FormulaColumn>());
      expect((outcome as FormulaColumn).values, [20001, 20101, null]);
      expect(outcome.unit, FormulaUnit.date);
    });

    test('la valeur liée se résume comme une colonne', () {
      final outcome = run('Somme(Responsable.Salaire)');
      expect((outcome as FormulaScalar).value, 5500);
    });
  });

  group('plusieurs lignes liées', () {
    test('les fonctions qui résument une colonne résument chaque ligne', () {
      expect(column('Somme(Projets.Budget)'), [300, 50, null]);
      expect(column('Nombre(Projets)'), [2, 1, 0]);
      expect(column('Max(Projets.Budget)'), [200, 50, null]);
      expect(column('Somme(Projets.Budget; 1000)'), [1300, 1050, 1000]);
      expect(column('Grande.Valeur(Projets.Budget; 2)'), [100, null, null]);
    });

    test('les fonctions de texte qui lisent des colonnes aussi', () {
      expect(texts('Joindre.Texte(" + "; Vrai; Projets)'), [
        'Site + Appli',
        'Logo',
        null,
      ]);
      expect(column('Nombre.Distinct(Projets)'), [2, 1, 0]);
    });

    test('une liste seule s\'affiche comme un texte', () {
      expect(texts('Projets'), ['Site, Appli', 'Logo', null]);
      expect(texts('Projets.Budget'), ['100, 200', '50', null]);
      expect(texts('"Projets : " & Projets'), [
        'Projets : Site, Appli',
        'Projets : Logo',
        'Projets : ',
      ]);
      expect(texts('Si(Validé; Projets; "aucun")'), [
        'Site, Appli',
        'aucun',
        null,
      ]);
    });

    test('un calcul sur une liste qui n\'est pas résumée est refusé', () {
      for (final source in [
        'Projets.Budget + 1',
        'Projets.Budget > 100',
        'Arrondi(Projets.Budget; 0)',
        'Somme.Si(Projets.Budget; Validé)',
        'Si(Projets.Budget; 1; 0)',
      ]) {
        expect(
          error(source),
          const FormulaError(
            FormulaErrorCode.listNeedsSummary,
            'Projets.Budget',
          ),
          reason: source,
        );
      }
      expect(
        error('Projets = "Site"'),
        const FormulaError(FormulaErrorCode.listNeedsSummary, 'Projets'),
      );
    });

    test('une liste est vide quand aucune de ses valeurs n\'est remplie', () {
      expect(column('Estvide(Projets)'), [0, 0, 1]);
    });
  });

  group('les cases à plusieurs valeurs', () {
    test('entrent dans un texte comme elles s\'affichent', () {
      expect(texts('Étiquettes'), ['Design, Urgent', 'Urgent', null]);
      expect(texts('Étiquettes & ""'), ['Design, Urgent', 'Urgent', null]);
      expect(column('Contient(Étiquettes; "urgent")'), [1, 1, 0]);
      expect(column('Étiquettes = "Urgent"'), [0, 1, 0]);
    });

    test('Nombre compte toujours les cases remplies de la colonne', () {
      expect((run('Nombre(Étiquettes)') as FormulaScalar).value, 2);
    });

    test('sans leurs valeurs, elles ne font que se compter', () {
      expect(
        error('Statut & ""'),
        const FormulaError(FormulaErrorCode.notText, 'Statut'),
      );
      expect(
        error('Statut'),
        const FormulaError(FormulaErrorCode.notNumeric, 'Statut'),
      );
    });
  });

  test('Nombre.Éléments compte les éléments de chaque case', () {
    expect(column('Nombre.Éléments(Étiquettes)'), [2, 1, 0]);
    expect(column('Nombre.Éléments(Projets)'), [2, 1, 0]);
    expect(column('Nombre.Éléments(Responsable.Nom)'), [1, 1, 0]);
  });

  group('un chemin qui ne mène nulle part', () {
    test('donne l\'erreur que la feuille indique', () {
      expect(
        error('Statut.Nom'),
        const FormulaError(FormulaErrorCode.notAReference, 'Statut'),
      );
    });

    test('dont le premier nom ne désigne rien est une colonne inconnue', () {
      expect(
        error('Inconnu.Nom'),
        const FormulaError(FormulaErrorCode.unknownColumn, 'Inconnu'),
      );
      expect(
        error('Inconnu'),
        const FormulaError(FormulaErrorCode.unknownColumn, 'Inconnu'),
      );
    });

    test('un point doit être suivi d\'un nom', () {
      expect(error('Responsable.').code, FormulaErrorCode.incomplete);
      expect(
        error('Responsable.2'),
        const FormulaError(FormulaErrorCode.unexpectedToken, '2'),
      );
      expect(
        error('.Salaire'),
        const FormulaError(FormulaErrorCode.unexpectedToken, '.'),
      );
    });
  });

  group('renommer', () {
    test('renamePaths reçoit chaque chemin et réécrit les noms changés', () {
      final paths = <List<String>>[];
      final renamed = engine.renamePaths(
        'Somme(Responsable.Salaire) + Salaire & Joindre.Texte(", "; Vrai; '
        'Projets)',
        (path) {
          paths.add(path);
          return path.length == 2 && path.last == 'Salaire'
              ? [path.first, 'Salaire brut']
              : null;
        },
      );
      expect(
        renamed,
        'Somme(Responsable.[Salaire brut]) + Salaire & Joindre.Texte(", "; '
        'Vrai; Projets)',
      );
      expect(paths, [
        ['Responsable', 'Salaire'],
        ['Salaire'],
        ['Vrai'],
        ['Projets'],
      ]);
    });

    test('renameColumn ne renomme que le premier nom d\'un chemin', () {
      expect(
        engine.renameColumn(
          'Responsable.Salaire + Salaire',
          from: 'Salaire',
          to: 'Paie',
        ),
        'Responsable.Salaire + Paie',
      );
      expect(
        engine.renameColumn(
          'Responsable.Salaire',
          from: 'Responsable',
          to: 'Chef de projet',
        ),
        '[Chef de projet].Salaire',
      );
    });
  });
}
