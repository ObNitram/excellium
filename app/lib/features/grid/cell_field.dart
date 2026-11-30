import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/workbook_fields.dart';
import '../editing/cell_entry.dart';
import 'grid_providers.dart';

/// Le champ de saisie affiché dans la case sélectionnée, à la place de son
/// texte, comme dans la maquette : on tape dans la case elle-même.
///
/// Il a la police, la taille et l'alignement du texte qu'il remplace, qui ne
/// bouge donc pas quand la case passe en saisie. Son contenu est celui de
/// [CellEntry], partagé avec la barre d'édition.
class CellField extends ConsumerStatefulWidget {
  const CellField({
    super.key,
    required this.cell,
    required this.style,
    required this.textAlign,
    required this.wrap,
  });

  final SelectedCell cell;
  final TextStyle style;
  final TextAlign textAlign;

  /// Vrai si le texte de la case passe à la ligne.
  final bool wrap;

  /// Largeur du curseur.
  static const double _cursorWidth = 2;

  /// Place qu'un champ de saisie réserve à son curseur, au bout du texte :
  /// le curseur et 1 px d'écart. La case l'ajoute à droite du champ, pour
  /// qu'un texte centré ou aligné à droite reste où il était affiché.
  static const double caretMargin = _cursorWidth + 1;

  @override
  ConsumerState<CellField> createState() => _CellFieldState();
}

class _CellFieldState extends ConsumerState<CellField> {
  final _focus = FocusNode();
  late final CellEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = ref.read(cellEntryProvider.notifier);
    _entry.cellField = _focus;
    WorkbookFields.register(_focus, pending: () => _entry.pending);
  }

  @override
  void dispose() {
    // La case suivante a peut-être déjà inscrit son champ.
    if (identical(_entry.cellField, _focus)) _entry.cellField = null;
    WorkbookFields.unregister(_focus);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Le style exact du texte remplacé : celui que `Text` aurait calculé ici,
    // sans rien hériter du style par défaut des champs de saisie.
    final style = DefaultTextStyle.of(context).style
        .merge(widget.style)
        .copyWith(inherit: false);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _entry.cancel,
      },
      child: TextField(
        controller: _entry.controller,
        focusNode: _focus,
        style: style,
        // Comme `Text` : la hauteur de ligne est celle du texte.
        strutStyle: StrutStyle.disabled,
        cursorWidth: CellField._cursorWidth,
        textAlign: widget.textAlign,
        maxLines: widget.wrap ? null : 1,
        // Même sur plusieurs lignes, Entrée valide.
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.done,
        // Ni cadre ni marge : le cadre est celui de la case sélectionnée.
        decoration: null,
        scrollPadding: EdgeInsets.zero,
        // Reprendre le focus, après un menu, laisse le curseur où il était.
        // Quand il le faut, c'est [CellEntry] qui sélectionne le texte.
        selectAllOnFocus: false,
        onSubmitted: (_) => _entry.submit(widget.cell, _focus),
      ),
    );
  }
}
