import 'package:material_ui/material_ui.dart';

/// The cursor is a hand while the area is clickable, an arrow otherwise.
///
/// On desktop, a plain [InkWell] keeps the arrow, and no theme can change that.
/// Every clickable area therefore uses this one; an area that is not a button
/// (a cell, a mock field) picks another cursor. This rule is enforced by
/// `architecture_test.dart`.
class AppInkWell extends InkWell {
  const AppInkWell({
    super.key,
    super.child,
    super.onTap,
    super.onSecondaryTap,
    super.onSecondaryTapUp,
    super.borderRadius,
    super.hoverColor,
    super.mouseCursor = WidgetStateMouseCursor.clickable,
  });
}
