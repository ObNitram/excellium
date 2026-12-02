import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Replaces a name on screen (column, sheet) while it is being changed: the
/// user types right where the name is displayed. The name is selected, so
/// typing replaces it.
///
/// Enter saves, and so does leaving the field, as for a cell; Escape gives up.
/// The frame and the background have to be drawn around it.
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

  final String name;
  final String semanticLabel;

  /// The field covers it entirely: clicking near the edge is still a click in
  /// the field.
  final double height;
  final TextStyle style;

  /// Shown when the field is empty.
  final String? hint;

  /// Receives the new name without surrounding spaces. Not called if the name
  /// has not changed: there is then nothing to undo.
  final Future<void> Function(String name) onSave;

  /// Called once the input is saved or given up; the field may be gone in the
  /// meantime.
  final VoidCallback onDone;

  /// Between the edge of the field and the text.
  static const double margin = 8;

  @override
  State<NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<NameField> {
  static const double _lineHeight = 16;

  late final TextEditingController _controller;
  final _focus = FocusNode();

  /// True once the input is saved or given up: losing focus afterwards must not
  /// save it a second time.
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
    // The focus is taken even if another field had it: `autofocus` would not do
    // so in that case.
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

  /// Enter, Escape or a click elsewhere: the focus goes back to what had it
  /// before.
  void _leave() =>
      _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);

  Future<void> _save() async {
    if (_finished) return;
    _finished = true;
    final name = _controller.text.trim();
    // The field may disappear during the save.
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
    // The exact style of the replaced text: the one `Text` would have computed
    // here, without the letter spacing specific to input fields.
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

/// A [NameField] in a rounded frame, like the other fields, that replaces a
/// name laid in a bar (tab, edit bar). It widens with the text, up to
/// [maxWidth].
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
    this.radius = 6,
  });

  final String name;
  final String semanticLabel;
  final TextStyle style;
  final String? hint;
  final double height;
  final double maxWidth;

  /// 14 for a name shown in a pill (a category).
  final double radius;
  final Future<void> Function(String name) onSave;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    // The field does not shrink below the width of the initial name, so that
    // what follows it does not move back when typing starts.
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
        borderRadius: BorderRadius.circular(radius),
      ),
      // The frame is drawn on top, without shrinking the field.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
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
