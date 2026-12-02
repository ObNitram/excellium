import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:material_ui/material_ui.dart';

/// A right click outside the field being typed in does not take the focus away
/// from it. When the click opens a menu, the menu takes the focus and gives it
/// back on closing, text and caret unchanged, as when the button of the menu
/// is clicked.
///
/// Flutter takes the focus away as soon as the button is pressed, before the
/// menu opens: too early for the menu to note whom to give it back to. The
/// field would also lose the position of its caret.
class RightClickKeepsTyping extends StatelessWidget {
  const RightClickKeepsTyping({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {EditableTextTapOutsideIntent: _UnfocusUnlessRightClick()},
    child: child,
  );
}

class _UnfocusUnlessRightClick
    extends ContextAction<EditableTextTapOutsideIntent> {
  @override
  Object? invoke(EditableTextTapOutsideIntent intent, [BuildContext? context]) {
    if (intent.pointerDownEvent.buttons & kSecondaryButton != 0) return null;
    // The behavior of Flutter, which this action overrides.
    return callingAction?.invoke(intent);
  }
}
