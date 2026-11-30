import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Le champ qui remplace un nom à l'écran (colonne, feuille), le temps de le
/// changer : on tape à l'endroit même où le nom est affiché. Le nom y est
/// sélectionné, taper le remplace.
///
/// Entrée enregistre ; quitter le champ aussi, comme pour une cellule ; Échap
/// abandonne. Le cadre et le fond sont à dessiner autour.
class NameField extends StatefulWidget {
  const NameField({
    super.key,
    required this.name,
    required this.semanticLabel,
    required this.height,
    required this.style,
    required this.onSave,
    required this.onDone,
    this.hint,
  });

  /// Le nom au départ.
  final String name;
  final String semanticLabel;

  /// Hauteur du champ. Il la couvre entièrement : cliquer au bord reste un
  /// clic dans le champ.
  final double height;
  final TextStyle style;

  /// Texte affiché quand le champ est vide.
  final String? hint;

  /// Enregistre le nouveau nom, sans espaces autour. N'est pas appelé si le
  /// nom n'a pas changé : il n'y a alors rien à annuler.
  final Future<void> Function(String name) onSave;

  /// Appelé une fois la saisie finie, enregistrée ou abandonnée ; le champ a
  /// pu disparaître entre-temps.
  final VoidCallback onDone;

  /// Marge entre le bord du champ et le texte.
  static const double margin = 8;

  @override
  State<NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<NameField> {
  static const double _lineHeight = 16;

  late final TextEditingController _controller;
  final _focus = FocusNode();

  /// Vrai dès que la saisie est enregistrée ou abandonnée : perdre le focus
  /// ensuite ne l'enregistre pas une seconde fois.
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController.fromValue(
      TextEditingValue(
        text: widget.name,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: widget.name.length,
        ),
      ),
    );
    // Le focus est pris même si un autre champ l'avait : `autofocus` ne le
    // ferait pas dans ce cas.
    _focus.requestFocus();
    _focus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) _save();
  }

  /// Entrée, Échap ou un clic ailleurs : le focus revient à ce qui l'avait
  /// avant.
  void _leave() =>
      _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);

  Future<void> _save() async {
    if (_finished) return;
    _finished = true;
    final name = _controller.text.trim();
    // Le champ peut disparaître pendant l'enregistrement.
    final onDone = widget.onDone;
    try {
      if (name != widget.name) await widget.onSave(name);
    } finally {
      onDone();
    }
  }

  void _cancel() {
    if (_finished) return;
    _finished = true;
    _leave();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.style.fontSize!;
    // Le style exact du texte remplacé : celui que `Text` aurait calculé ici,
    // sans l'espacement des lettres propre aux champs de saisie.
    final style = DefaultTextStyle.of(context).style
        .merge(widget.style)
        .copyWith(
          height: _lineHeight / size,
          leadingDistribution: TextLeadingDistribution.even,
          inherit: false,
        );
    return Semantics(
      label: widget.semanticLabel,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
        child: Center(
          widthFactor: 1,
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            style: style,
            strutStyle: StrutStyle.disabled,
            decoration: InputDecoration(
              isCollapsed: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(
                horizontal: NameField.margin,
                vertical: (widget.height - _lineHeight) / 2,
              ),
              hintText: widget.hint,
              hintStyle: style.copyWith(color: AppColors.textMuted),
            ),
            scrollPadding: EdgeInsets.zero,
            onTapOutside: (_) => _leave(),
            onEditingComplete: () {
              _save();
              _leave();
            },
          ),
        ),
      ),
    );
  }
}

/// Un [NameField] dans un cadre arrondi, comme les autres champs : à la place
/// d'un nom posé dans une barre (onglet, barre d'édition). Il s'élargit avec
/// le texte, jusqu'à [maxWidth].
class NameBox extends StatelessWidget {
  const NameBox({
    super.key,
    required this.name,
    required this.semanticLabel,
    required this.style,
    required this.onSave,
    required this.onDone,
    this.hint,
    this.height = AppSizes.smallControl,
    this.maxWidth = 240,
  });

  final String name;
  final String semanticLabel;
  final TextStyle style;
  final String? hint;
  final double height;
  final double maxWidth;
  final Future<void> Function(String name) onSave;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    // La largeur du nom de départ : le champ ne rétrécit pas en dessous, pour
    // que ce qui le suit ne recule pas quand on commence à taper.
    final painter = TextPainter(
      text: TextSpan(
        text: name.isEmpty ? hint : name,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 2 * NameField.margin + 3;
    painter.dispose();
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(6),
      ),
      // Le cadre est dessiné par-dessus, sans réduire le champ.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.accent, width: 2),
      ),
      constraints: BoxConstraints(
        minWidth: width.clamp(48, maxWidth),
        maxWidth: maxWidth,
        maxHeight: height,
      ),
      child: IntrinsicWidth(
        child: NameField(
          name: name,
          semanticLabel: semanticLabel,
          hint: hint,
          height: height,
          style: style,
          onSave: onSave,
          onDone: onDone,
        ),
      ),
    );
  }
}
