import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/columns/column_buttons.dart';
import 'package:excellium_app/features/editing/edit_bar.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_app/shared/popover.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// In the edit bar, pressing the name or the type of the column changes them.
/// In Linux mode and with the mouse, where a field gives up focus as soon as
/// there is a click elsewhere.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  final bar = find.byType(EditBar);
  final nameButton = find.byType(ColumnNameButton);
  final typeButton = find.byKey(const Key('edit-type'));
  final field = find.byType(NameField);
  final panel = find.byKey(const Key('popover-panel'));

  Finder inBar(String text) =>
      find.descendant(of: bar, matching: find.text(text));

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> clickVoid(WidgetTester tester) async {
    await tester.tapAt(const Offset(1500, 600), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    String? select,
    Size size = const Size(1600, 1000),
  }) async {
    container = await pumpApp(tester, book.store, size: size);
    await click(tester, find.text('Tâches'));
    if (select != null) await click(tester, cell(select));
  }

  Future<String> at(String name, [int row = 1]) async =>
      '${(await book.column(name)).letter}$row';

  EditableText editable(WidgetTester tester, Finder inside) =>
      tester.widget<EditableText>(
        find.descendant(of: inside, matching: find.byType(EditableText)),
      );

  Future<void> submit(WidgetTester tester, String name) async {
    await tester.enterText(field, name);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  bool canUndo(WidgetTester tester) =>
      tester
          .widget<IconBtn>(
            find.ancestor(
              of: find.byTooltip('Annuler (Ctrl+Z)'),
              matching: find.byType(IconBtn),
            ),
          )
          .onPressed !=
      null;

  Future<void> undo(WidgetTester tester) =>
      click(tester, find.byTooltip('Annuler (Ctrl+Z)'));

  Future<ColumnDef> byId(ColumnId id) async =>
      (await book.columns()).firstWhere((column) => column.id == id);

  testWidgets('la case colorée montre le nom de la colonne et la ligne', (
    tester,
  ) async {
    await open(tester, select: await at('Budget'));
    expect(editReference('Budget:1'), findsOne);
    expect(inBar('Nombre'), findsOne);

    await click(tester, cell(await at('Échéance', 3)));
    expect(editReference('Échéance:3'), findsOne);
    expect(inBar('Date'), findsOne);
    // The name is written only once in the bar.
    expect(inBar('Échéance'), findsOne);
  }, variant: linux);

  testWidgets('une colonne sans nom montre sa lettre', (tester) async {
    await book.service.renameColumn(await book.column('Budget'), '');
    await open(tester, select: 'B2');
    expect(editReference('B:2'), findsOne);
  }, variant: linux);

  testWidgets('une case de calcul n\'a ni l\'un ni l\'autre', (tester) async {
    await open(tester);
    container.read(calcPaneProvider.notifier).show();
    await tester.pumpAndSettle();
    await click(
      tester,
      find.bySemanticsLabel(RegExp('^Case de calcul 1, colonne Budget')),
    );
    expect(inBar('Calcul 1 · Budget'), findsOne);
    expect(nameButton, findsNothing);
    expect(typeButton, findsNothing);
  }, variant: linux);

  group('nom', () {
    testWidgets('appuyer dessus le remplace par un champ, sans déplacer le '
        'texte ni changer la hauteur de la barre', (tester) async {
      await open(tester, select: await at('Budget'));
      final height = tester.getSize(bar).height;
      final before = tester.getTopLeft(inBar('Budget')).dx;
      await click(tester, nameButton);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.descendant(of: bar, matching: field), findsOne);
      final text = editable(tester, field);
      expect(text.focusNode.hasFocus, isTrue);
      expect(text.controller.selection.start, 0);
      expect(text.controller.selection.end, 'Budget'.length);
      expect(
        tester
            .getTopLeft(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .dx,
        moreOrLessEquals(before, epsilon: 0.1),
      );
      expect(tester.getSize(bar).height, height);
    }, variant: linux);

    testWidgets('Entrée enregistre, en une étape, et la saisie reprend dans la '
        'cellule où elle en était', (tester) async {
      await open(tester, select: 'A1');
      final id = (await book.column('Tâche')).id;
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Maquettes',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await tester.pumpAndSettle();
      await click(tester, nameButton);
      await submit(tester, '  Sujet ');

      expect(field, findsNothing);
      expect((await byId(id)).name, 'Sujet');
      expect(editReference('Sujet:1'), findsOne);
      expect(find.byTooltip('Options de la colonne Sujet'), findsOne);
      final typing = editable(tester, cellField('A1'));
      expect(typing.focusNode.hasFocus, isTrue);
      expect(typing.controller.text, 'Maquettes');
      expect(
        typing.controller.selection,
        const TextSelection.collapsed(offset: 4),
      );

      await undo(tester);
      expect((await byId(id)).name, 'Tâche');
      expect(canUndo(tester), isFalse);
    }, variant: linux);

    testWidgets('Échap abandonne', (tester) async {
      await open(tester, select: 'A1');
      await click(tester, nameButton);
      await tester.enterText(field, 'Sujet');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(field, findsNothing);
      expect(editReference('Tâche:1'), findsOne);
      expect(canUndo(tester), isFalse);
      expect(editable(tester, cellField('A1')).focusNode.hasFocus, isTrue);
    }, variant: linux);

    testWidgets('cliquer ailleurs enregistre', (tester) async {
      await open(tester, select: 'A1');
      final id = (await book.column('Tâche')).id;
      Future<void> rename(String name) async {
        await click(tester, nameButton);
        await tester.enterText(field, name);
      }

      Future<void> expectName(String name, String where) async {
        expect(field, findsNothing, reason: where);
        expect((await byId(id)).name, name, reason: where);
      }

      await rename('Un');
      await clickVoid(tester);
      await expectName('Un', 'vide');

      await rename('Deux');
      await click(tester, cellField('A1'));
      await expectName('Deux', 'champ de la cellule');

      await rename('Trois');
      await click(tester, find.byTooltip('Gras'));
      await expectName('Trois', 'barre de style');

      await rename('Quatre');
      await click(tester, typeButton);
      await expectName('Quatre', 'type');
      // The same click dropped down the list.
      expect(panel, findsOne);
      await click(tester, typeButton);

      await rename('Cinq');
      await click(tester, find.byTooltip('Vider la cellule'));
      await expectName('Cinq', 'bouton de la barre');

      await rename('Six');
      await click(tester, cell(await at('Budget', 2)));
      await expectName('Six', 'autre colonne');
      expect(editReference('Budget:2'), findsOne);
    }, variant: linux);

    testWidgets('un nom vide rétablit la lettre', (tester) async {
      await open(tester, select: await at('Budget'));
      final id = (await book.column('Budget')).id;
      await click(tester, nameButton);
      await submit(tester, '  ');
      expect((await byId(id)).name, '');
      expect(editReference('B:1'), findsOne);

      await click(tester, nameButton);
      expect(editable(tester, field).controller.text, '');
      expect(find.descendant(of: field, matching: find.text('B')), findsOne);
    }, variant: linux);

    testWidgets('le même nom ne crée pas d\'étape d\'annulation', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, nameButton);
      await submit(tester, 'Tâche');
      expect(canUndo(tester), isFalse);
    }, variant: linux);

    testWidgets('la colonne entière sélectionnée se renomme aussi', (
      tester,
    ) async {
      await open(tester);
      final column = await book.column('Budget');
      container.read(selectionProvider.notifier).selectColumn(column.id);
      await tester.pumpAndSettle();
      expect(editReference('Budget'), findsOne);

      await click(tester, nameButton);
      await submit(tester, 'Coût');
      expect((await byId(column.id)).name, 'Coût');
      expect(editReference('Coût'), findsOne);
    }, variant: linux);
  });

  group('type', () {
    testWidgets('appuyer dessus déroule la liste des types, le sien coché', (
      tester,
    ) async {
      await open(tester, select: await at('Budget'));
      await click(tester, typeButton);

      expect(panel, findsOne);
      for (final label in [
        'Texte',
        'Nombre',
        'Pourcentage',
        'Date',
        'Durée',
        'Catégorie unique',
        'Catégorie multiple',
        'Booléen',
        'Référence',
        'Formule',
      ]) {
        expect(inPanel(label), findsOne, reason: label);
      }
      final rect = tester.getRect(panel);
      final button = tester.getRect(typeButton);
      expect(rect.top, greaterThan(button.bottom));
      expect(rect.left, moreOrLessEquals(button.left, epsilon: 1));
      for (final (label, selected) in [('Nombre', true), ('Texte', false)]) {
        final item = find.ancestor(
          of: inPanel(label),
          matching: find.byType(PanelItem),
        );
        expect(tester.widget<PanelItem>(item).selected, selected);
      }

      await click(tester, typeButton);
      expect(panel, findsNothing);
    }, variant: linux);

    testWidgets('en choisir un l\'applique, referme la liste et passe la '
        'saisie au nouvel éditeur', (tester) async {
      final ref = await at('Budget');
      await open(tester, select: ref);
      final id = (await book.column('Budget')).id;
      await click(tester, typeButton);
      await click(tester, inPanel('Texte'));

      expect(panel, findsNothing);
      expect((await byId(id)).type, ColumnType.text);
      expect(inBar('Texte'), findsOne);
      final typing = editable(tester, cellField(ref));
      expect(typing.focusNode.hasFocus, isTrue);
      expect(typing.controller.text, '1200');
      expect(typing.controller.selection.end, 4);

      await undo(tester);
      expect((await byId(id)).type, ColumnType.number);
      expect(canUndo(tester), isFalse);
    }, variant: linux);

    testWidgets('vers une catégorie, c\'est la case qui prend la saisie, pour '
        'y chercher', (tester) async {
      await open(tester, select: 'A1');
      await click(tester, typeButton);
      await click(tester, inPanel('Catégorie unique'));

      final typing = editable(tester, cellField('A1'));
      expect(typing.focusNode.hasFocus, isTrue);
      expect(typing.controller.text, isEmpty);
      expect(await book.cell(0, 'Tâche'), CategoryValue.single('Maquette'));
    }, variant: linux);

    testWidgets('ce qui est en train d\'être tapé est enregistré avant', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await tester.enterText(barField(), 'Refonte');
      await click(tester, typeButton);
      await click(tester, inPanel('Catégorie unique'));
      expect(await book.cell(0, 'Tâche'), CategoryValue.single('Refonte'));
    }, variant: linux);

    testWidgets('une saisie en cours que le nouveau type effacerait est '
        'comptée dans la question', (tester) async {
      final column = await book.column('Tâche');
      for (final (index, row) in (await book.rows()).indexed) {
        await book.store.rows.setCell(
          row.id,
          column.id,
          TextValue('${index + 1}'),
        );
      }
      await open(tester, select: 'A1');
      await tester.enterText(barField(), 'abc');
      await click(tester, typeButton);
      await click(tester, inPanel('Nombre'));

      expect(
        find.text(
          'Une valeur sur 3 ne peut pas être convertie en Nombre : elle sera '
          'effacée. Ctrl+Z annule le changement.',
        ),
        findsOne,
      );

      await click(tester, find.text('Annuler'));
      // The entry was saved before the question, as when leaving the cell.
      expect(await book.cell(0, 'Tâche'), const TextValue('abc'));
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(panel, findsOne);
    }, variant: linux);

    testWidgets('une saisie refusée est abandonnée', (tester) async {
      await open(tester, select: await at('Budget'));
      await tester.enterText(barField(), 'abc');
      await click(tester, typeButton);
      await click(tester, inPanel('Texte'));
      expect(await book.cell(0, 'Budget'), const TextValue('1200'));
      expect(editable(tester, barField()).controller.text, '1200');
    }, variant: linux);

    testWidgets('le même type referme la liste sans rien changer', (
      tester,
    ) async {
      await open(tester, select: await at('Budget'));
      await tester.enterText(barField(), '13');
      await click(tester, typeButton);
      await click(tester, inPanel('Nombre'));

      expect(panel, findsNothing);
      expect(canUndo(tester), isFalse);
      // The current input is neither confirmed nor lost.
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
      expect(editable(tester, barField()).controller.text, '13');
    }, variant: linux);

    testWidgets('Échap referme la liste, la saisie reprend', (tester) async {
      await open(tester, select: 'A1');
      await click(tester, typeButton);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(editable(tester, cellField('A1')).focusNode.hasFocus, isTrue);
    }, variant: linux);

    testWidgets('une référence devient telle en choisissant sa feuille, '
        'dans un panneau à côté de la liste, qui reste ouverte', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, typeButton);
      await click(tester, inPanel('Référence'));
      expect(panel, findsNWidgets(2));
      final types = tester.getRect(panel.first);
      final reference = tester.getRect(panel.last);
      expect(reference.left, greaterThan(types.right));
      expect((await book.column('Tâche')).type, ColumnType.text);

      await click(tester, inPanel('Équipe'));
      await click(tester, find.text('Changer le type'));
      final column = await book.column('Tâche');
      expect(column.type, ColumnType.reference);
      expect(column.reference?.targetSheetId, book.team.id);
      expect(panel, findsNWidgets(2));
      expect(inBar('Référence (Équipe)'), findsOne);
    }, variant: linux);

    testWidgets('une formule sélectionne la colonne pour l\'écrire', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, typeButton);
      await click(tester, inPanel('Formule'));
      await click(tester, find.text('Changer le type'));

      expect(panel, findsNothing);
      expect(container.read(selectionProvider), isA<ColumnSelected>());
      expect(editReference('Tâche'), findsOne);
      final formula = find.descendant(
        of: bar,
        matching: find.byType(TextField),
      );
      expect(editable(tester, formula).focusNode.hasFocus, isTrue);

      // From there, it can also be changed.
      await click(tester, typeButton);
      await click(tester, inPanel('Texte'));
      expect((await book.column('Tâche')).type, ColumnType.text);
    }, variant: linux);

    testWidgets(
      'changer de type depuis le menu de la colonne marche toujours',
      (tester) async {
        await open(tester);
        await click(tester, find.byTooltip('Options de la colonne Budget'));
        await click(tester, find.textContaining('Type : Nombre'));
        await click(tester, inPanel('Texte'));
        expect(panel, findsNothing);
        expect((await book.column('Budget')).type, ColumnType.text);
      },
      variant: linux,
    );
  });

  testWidgets('dans une fenêtre étroite, un long nom est coupé et rien ne '
      'déborde', (tester) async {
    final column = await book.column('Échéance');
    await book.service.renameColumn(column, 'Une échéance au nom interminable');
    await open(tester, size: const Size(700, 900));
    for (final column in await book.columns()) {
      final row = (await book.rows()).first;
      container.read(selectionProvider.notifier).select(row.id, column.id);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: column.label);

      await click(tester, nameButton);
      await tester.enterText(field, 'Un nom vraiment interminable ' * 3);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'champ ${column.label}');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
  }, variant: linux);

  testWidgets('le nom et le type réagissent au survol', (tester) async {
    /// The color actually displayed, read from the image: a hover painted under
    /// an opaque background exists, but cannot be seen.
    Future<Color> pixel(Offset at) async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final color = await tester.runAsync(() async {
        final image = await layer.toImage(
          Rect.fromLTWH(at.dx.floorToDouble(), at.dy.floorToDouble(), 1, 1),
        );
        final bytes = (await image.toByteData())!;
        image.dispose();
        return Color.fromARGB(
          255,
          bytes.getUint8(0),
          bytes.getUint8(1),
          bytes.getUint8(2),
        );
      });
      return color!;
    }

    await open(tester);
    Future<void> expectHover(Finder target, Color rest, Color hover) async {
      final rect = tester.getRect(target);
      final background = rect.centerLeft + const Offset(4, 0);
      expect(await pixel(background), rest);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(rect.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        await pixel(background),
        isSameColorAs(hover, threshold: 2 / 255),
        reason: '$target',
      );
      await mouse.moveTo(const Offset(1500, 900));
      await tester.pumpAndSettle();
    }

    await click(tester, cell('A1'));
    final pillHover = Color.alphaBlend(
      AppColors.hoverOnTint,
      AppColors.accentTint,
    );
    await expectHover(nameButton, AppColors.accentTint, pillHover);
    await expectHover(typeButton, AppColors.surface, AppColors.hover);
    final column = await book.column('Budget');
    container.read(selectionProvider.notifier).selectColumn(column.id);
    await tester.pumpAndSettle();
    await expectHover(
      nameButton,
      AppColors.accentTint,
      Color.alphaBlend(AppColors.hoverOnTint, AppColors.accentTint),
    );
  }, variant: linux);
}
