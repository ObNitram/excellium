import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/controls.dart';
import '../../shared/date_dropdown.dart';
import '../../shared/providers.dart';
import '../../shared/workbook_fields.dart';
import '../../shared/segmented.dart';
import '../columns/column_buttons.dart';
import '../grid/grid_providers.dart';
import 'calc_editor.dart';
import 'cell_entry.dart';
import 'reference_picker.dart';

/// Barre d'édition : remplit la cellule sélectionnée avec l'éditeur adapté au
/// type de sa colonne.
///
/// Pour un type qui se tape au clavier, son champ montre la même saisie que
/// celui de la case (voir [CellEntry]) : on tape dans l'un ou dans l'autre.
class EditBar extends ConsumerStatefulWidget {
  const EditBar({super.key});

  @override
  ConsumerState<EditBar> createState() => _EditBarState();
}

class _EditBarState extends ConsumerState<EditBar> {
  final _categoryController = TextEditingController();
  final _focusNode = FocusNode();
  final _categoryFocus = FocusNode();
  late final CellEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = ref.read(cellEntryProvider.notifier);
    WorkbookFields.register(_focusNode, pending: () => _entry.pending);
    WorkbookFields.register(
      _categoryFocus,
      pending: () => _categoryController.text.isNotEmpty,
    );
  }

  @override
  void dispose() {
    WorkbookFields.unregister(_focusNode);
    WorkbookFields.unregister(_categoryFocus);
    _categoryController.dispose();
    _focusNode.dispose();
    _categoryFocus.dispose();
    super.dispose();
  }

  /// Donne la saisie à l'éditeur de la cellule sélectionnée, une fois
  /// l'écran reconstruit pour elle : le champ de la case, ou celui de la
  /// barre si la case n'est pas à l'écran. Le texte est sélectionné en
  /// entier : taper remplace la valeur, comme dans un tableur.
  ///
  /// Un booléen ou une référence n'ont pas de champ de saisie : rien ne se
  /// passe. Les formules et les cases de calcul ont leur propre champ, qui
  /// suit [editRequestProvider] de son côté.
  void _startEditing() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Le champ à viser dépend du type de la colonne affichée maintenant,
      // pas des champs qui ont existé pour la cellule précédente.
      switch (ref.read(selectedCellProvider)?.column.type) {
        case ColumnType.text:
        case ColumnType.number:
        case ColumnType.percent:
        case ColumnType.date:
        case ColumnType.duration:
          (_entry.cellField ?? _focusNode).requestFocus();
          _entry.selectAll();
        case ColumnType.singleCategory:
        case ColumnType.multiCategory:
          _categoryFocus.requestFocus();
        case ColumnType.boolean:
        case ColumnType.reference:
        case ColumnType.formula:
        case null:
          break;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(editRequestProvider, (_, _) => _startEditing());
    final error = ref.watch(cellEntryProvider);
    final cell = ref.watch(selectedCellProvider);
    final selection = ref.watch(selectionProvider);
    final column = ref.watch(selectedColumnProvider);
    final calcColumn = ref.watch(calcColumnProvider);

    final Widget content;
    if (calcColumn != null && selection != null) {
      // Une case de calcul : en bas de la grille, ou sur une ligne de groupe.
      final bottom = selection is CalcCellSelected;
      content = _Line(
        reference: bottom
            ? 'Calcul ${selection.index + 1} · ${calcColumn.label}'
            : 'Calcul de groupe · ${calcColumn.label}',
        icon: AppIcons.formula,
        type: bottom ? 'Case de calcul' : 'Opération de groupe',
        child: CalcEditor(column: calcColumn, selection: selection),
      );
    } else if (selection is ColumnSelected &&
        column != null &&
        column.type == ColumnType.formula) {
      // Une colonne Formule a une seule formule pour toutes ses lignes.
      content = _Line(
        column: column,
        child: FormulaEditor(column: column),
      );
    } else if (selection is ColumnSelected && column != null) {
      content = _Line(
        column: column,
        child: const Text(
          'Colonne entière sélectionnée : les réglages de la barre de '
          'style s\'appliquent à toutes ses cellules.',
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppColors.textSubtle,
          ),
        ),
      );
    } else if (cell == null) {
      content = const Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Sélectionnez une cellule pour la modifier.',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Même hauteur d'un type de colonne à l'autre : la grille ne bouge
          // pas quand on change de cellule. Seule une longue liste de
          // catégories, qui passe à la ligne, agrandit la barre.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _editorHeight),
            child: _Line(
              column: cell.column,
              row: cell.row.position + 1,
              beforeType: () => _keepTyped(cell),
              // La saisie passe à l'éditeur du nouveau type.
              afterType: ref.read(editRequestProvider.notifier).request,
              trailing: cell.column.type == ColumnType.formula
                  // Une cellule calculée ne se vide pas.
                  ? null
                  : IconBtn(
                      tooltip: 'Vider la cellule',
                      icon: AppIcons.close,
                      onPressed: () => ref
                          .read(workbookServiceProvider)
                          .setValue(cell.row, cell.column, null),
                    ),
              child: _editor(cell, error),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    const AppIcon(
                      AppIcons.error,
                      size: 14,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _message(error),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return LinedBox(
      // + 1 pour la bordure : la barre a la même hauteur vide ou remplie.
      // 32 px de champ, 8 px de marge en haut et en bas, 1 px de bordure.
      constraints: const BoxConstraints(minHeight: AppSizes.barHeight + 1),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: AppColors.surface,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      alignment: Alignment.centerLeft,
      child: content,
    );
  }

  static const double _editorHeight = 32;

  /// Enregistre ce qui est en train d'être tapé dans [cell], comme en la
  /// quittant : changer le type de la colonne le perdrait. Une saisie refusée
  /// est abandonnée.
  Future<void> _keepTyped(SelectedCell cell) async {
    if (!_entry.pending || !typedInCell(cell.column.type)) return;
    final typed = _entry.controller.text;
    _entry.cancel();
    await ref
        .read(workbookServiceProvider)
        .enterText(cell.row, cell.column, typed);
  }

  Widget _editor(SelectedCell cell, CellInputError? error) {
    final service = ref.read(workbookServiceProvider);
    final value = cell.row[cell.column.id];
    switch (cell.column.type) {
      case ColumnType.formula:
        return FormulaEditor(column: cell.column);

      case ColumnType.boolean:
        return Align(
          alignment: Alignment.centerLeft,
          child: Segmented<bool>(
            selected: value is BoolValue && value.value,
            onSelected: (next) =>
                service.setValue(cell.row, cell.column, BoolValue(next)),
            padding: 14,
            minSegmentWidth: 64,
            options: const [
              (value: true, label: 'Vrai', icon: null),
              (value: false, label: 'Faux', icon: null),
            ],
          ),
        );

      case ColumnType.reference:
        return ReferencePicker(row: cell.row, column: cell.column);

      case ColumnType.singleCategory:
      case ColumnType.multiCategory:
        return _categories(cell, value);

      case ColumnType.number:
      case ColumnType.percent:
        final number = value is NumberValue ? value.number : 0.0;
        return Row(
          children: [
            IconBtn(
              tooltip: 'Diminuer de 1',
              icon: AppIcons.minus,
              iconSize: 14,
              bordered: true,
              onPressed: () => service.setValue(
                cell.row,
                cell.column,
                NumberValue(number - 1),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(width: 180, child: _textField(cell, error)),
            if (cell.column.type == ColumnType.percent) ...[
              const SizedBox(width: 4),
              const Padding(
                padding: EdgeInsets.only(left: 2, right: 4),
                child: Text(
                  '%',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSubtle,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            IconBtn(
              tooltip: 'Augmenter de 1',
              icon: AppIcons.plus,
              iconSize: 14,
              bordered: true,
              onPressed: () => service.setValue(
                cell.row,
                cell.column,
                NumberValue(number + 1),
              ),
            ),
          ],
        );

      case ColumnType.date:
        return Row(
          children: [
            SizedBox(
              width: _dateFieldWidth,
              child: _textField(
                cell,
                error,
                // Le bouton du calendrier est dans le champ, comme celui
                // d'un champ date de navigateur.
                suffix: DateDropdown(
                  value: value is DateValue ? value : null,
                  initial: _typedDate,
                  // Le calendrier s'aligne sur la gauche du champ, pas sur
                  // son bouton.
                  dx: _dateButtonWidth - _dateFieldWidth,
                  onChanged: (date) => _setDate(cell, date),
                  anchorBuilder: (context, toggle, _) => IconBtn(
                    tooltip: 'Choisir une date',
                    icon: AppIcons.calendar,
                    iconSize: 14,
                    size: 28,
                    onPressed: toggle,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, _editorHeight),
              ),
              onPressed: () => service.setValue(
                cell.row,
                cell.column,
                DateValue.fromDateTime(DateTime.now()),
              ),
              child: const Text('Aujourd\'hui'),
            ),
          ],
        );

      case ColumnType.duration:
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(width: 180, child: _textField(cell, error)),
        );

      case ColumnType.text:
        return _textField(cell, error);
    }
  }

  /// Largeur du champ d'une date, et de la place de son bouton à droite.
  static const double _dateFieldWidth = 180;
  static const double _dateButtonWidth = 32;

  /// La date en train d'être tapée, si c'en est une.
  DateValue? _typedDate() =>
      switch (parseCellInput(ColumnType.date, _entry.controller.text)) {
        CellInputOk(value: final DateValue date) => date,
        _ => null,
      };

  /// Enregistre la date choisie dans le calendrier. Elle remplace ce qui
  /// était en train d'être tapé.
  Future<void> _setDate(SelectedCell cell, DateValue? date) {
    _entry.cancel();
    return ref
        .read(workbookServiceProvider)
        .setValue(cell.row, cell.column, date);
  }

  Widget _textField(
    SelectedCell cell,
    CellInputError? error, {
    Widget? suffix,
  }) {
    final type = cell.column.type;
    // Une date est à gauche de son bouton, comme dans un champ date de
    // navigateur.
    final alignRight =
        type != ColumnType.date &&
        defaultAlignment(type) == TextAlignment.right;
    return SizedBox(
      height: _editorHeight,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _entry.cancel,
        },
        child: TextField(
          controller: _entry.controller,
          focusNode: _focusNode,
          style: const TextStyle(fontSize: 13),
          textAlignVertical: TextAlignVertical.center,
          textAlign: alignRight ? TextAlign.right : TextAlign.left,
          // Reprendre le focus, après un menu, laisse le curseur où il était.
          selectAllOnFocus: false,
          decoration: InputDecoration(
            hintText: _hint(type),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 6,
            ),
            enabledBorder: error == null
                ? null
                : fieldBorder(color: AppColors.danger),
            focusedBorder: error == null
                ? null
                : OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(
                      color: AppColors.danger,
                      width: 2,
                    ),
                  ),
            suffixIcon: suffix,
            suffixIconConstraints: const BoxConstraints(minWidth: 32),
          ),
          onSubmitted: (_) => _entry.submit(cell, _focusNode),
        ),
      ),
    );
  }

  /// Catégories proposées en pastilles, plus un champ pour en créer une.
  Widget _categories(SelectedCell cell, CellValue? value) {
    final service = ref.read(workbookServiceProvider);
    final rows = ref.watch(rowsProvider(cell.row.sheetId)).value ?? const [];
    final all = categoriesOf(cell.column, rows);
    final current = value is CategoryValue
        ? value.categories
        : const <String>[];

    Future<void> add() async {
      final name = _categoryController.text.trim();
      if (name.isEmpty) return;
      _categoryController.clear();
      if (current.contains(name)) return;
      await service.toggleCellCategory(cell.row, cell.column, name);
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (all.isEmpty)
          const Text(
            'Aucune catégorie dans cette colonne pour l\'instant.',
            style: AppText.help,
          ),
        for (final category in all)
          _CategoryToggle(
            key: Key('category-$category'),
            label: category,
            selected: current.contains(category),
            onTap: () =>
                service.toggleCellCategory(cell.row, cell.column, category),
          ),
        SizedBox(
          width: 170,
          height: 28,
          child: TextField(
            controller: _categoryController,
            focusNode: _categoryFocus,
            selectAllOnFocus: false,
            style: const TextStyle(fontSize: 13),
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: 'Nouvelle catégorie',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              enabledBorder: _pill(AppColors.fieldBorder),
              border: _pill(AppColors.fieldBorder),
              focusedBorder: _pill(AppColors.accent, width: 2),
            ),
            onSubmitted: (_) => add(),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.only(left: 8, right: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: add,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(AppIcons.plus, size: 14, color: AppColors.accent),
              SizedBox(width: 6),
              Text('Ajouter'),
            ],
          ),
        ),
      ],
    );
  }

  static OutlineInputBorder _pill(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  static String _hint(ColumnType type) => switch (type) {
    ColumnType.text => 'Saisir un texte',
    ColumnType.number || ColumnType.percent => '0',
    ColumnType.date => 'JJ/MM/AAAA',
    ColumnType.duration => '1:30 ou 45 min',
    _ => '',
  };

  static String _message(CellInputError error) => switch (error) {
    CellInputError.notANumber => 'Saisissez un nombre, par exemple 12,5.',
    CellInputError.notADate => 'Saisissez une date, par exemple 04/12/2026.',
    CellInputError.notADuration =>
      'Saisissez une durée, par exemple 1:30 ou 45 min.',
    CellInputError.notABoolean => 'Saisissez vrai ou faux.',
    CellInputError.notTypable => 'Ce type ne se saisit pas au clavier.',
  };
}

class _Reference extends StatelessWidget {
  const _Reference(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('edit-reference'),
      constraints: const BoxConstraints(minWidth: 56),
      height: 32,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppColors.accentTint,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.accent,
        ),
      ),
    );
  }
}

/// Une ligne de la barre d'édition : case colorée, type, trait, éditeur et
/// action éventuelle à droite.
///
/// Pour une cellule ou une colonne, appuyer sur la case colorée renomme la
/// colonne et appuyer sur le type en change. Une case de calcul affiche
/// [reference], [icon] et [type], qui ne se modifient pas ici.
class _Line extends StatelessWidget {
  const _Line({
    this.column,
    this.row,
    this.beforeType,
    this.afterType,
    this.reference,
    this.icon,
    this.type,
    required this.child,
    this.trailing,
  });

  final ColumnDef? column;

  /// Voir [ColumnNameButton].
  final int? row;

  /// Voir [ColumnTypeButton].
  final Future<void> Function()? beforeType;
  final VoidCallback? afterType;
  final String? reference;
  final AppIconData? icon;
  final String? type;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final column = this.column;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          if (column != null) ...[
            KeyedSubtree(
              key: const Key('edit-reference'),
              child: ColumnNameButton(
                key: ValueKey(column.id),
                column: column,
                row: row,
                // Dans une fenêtre étroite, il laisse la place à l'éditeur.
                maxWidth: (box.maxWidth / 3.5).clamp(96, 240),
              ),
            ),
            // 8 px de moins que l'écart voulu : le bouton a sa marge.
            const SizedBox(width: 2),
            ColumnTypeButton(
              key: const Key('edit-type'),
              column: column,
              before: beforeType,
              after: afterType,
            ),
            const SizedBox(width: 2),
          ] else ...[
            _Reference(reference!),
            const SizedBox(width: 10),
            AppIcon(icon!, size: 14, color: AppColors.textMuted),
            const SizedBox(width: 6),
            Text(
              type!,
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(width: 10),
          ],
          const VSeparator(),
          const SizedBox(width: 10),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
          if (trailing case final action?) ...[
            const SizedBox(width: 10),
            action,
          ],
        ],
      ),
    );
  }
}

class _CategoryToggle extends StatelessWidget {
  const _CategoryToggle({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.text;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.accentTint : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppColors.accent : AppColors.fieldBorder,
          ),
        ),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: AppSizes.smallControl,
            padding: EdgeInsets.only(left: selected ? 8 : 12, right: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  AppIcon(AppIcons.check, size: 14, color: color),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: color,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
