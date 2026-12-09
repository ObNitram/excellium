import 'package:material_ui/material_ui.dart';

/// The cursor is a hand while the area is clickable, an arrow otherwise.
///
/// On desktop, a plain [InkWell] keeps the arrow, and no theme can change that.
/// Every clickable area therefore uses this one, or [InklessTapArea] in the
/// rows of the grid; an area that is not a button (a cell, a mock field) picks
/// another cursor. This rule is enforced by `architecture_test.dart`.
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

/// Like [AppInkWell], but it paints its hover itself, behind [child], rather
/// than on the ink of a [Material].
///
/// On a colored background, an ink well needs a Material of its own between
/// the background and itself, or the background hides its hover: the two
/// together cost several times more than this area. That matters in each row
/// of the grid, built again for every row that scrolls into view.
class InklessTapArea extends StatefulWidget {
  const InklessTapArea({
    super.key,
    required this.onTap,
    this.onSecondaryTap,
    this.hoverColor,
    this.borderRadius,
    required this.child,
  });

  final VoidCallback onTap;
  final VoidCallback? onSecondaryTap;

  /// That of the theme by default, as for an ink well.
  final Color? hoverColor;

  final BorderRadius? borderRadius;
  final Widget child;

  @override
  State<InklessTapArea> createState() => _InklessTapAreaState();
}

class _InklessTapAreaState extends State<InklessTapArea> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onSecondaryTap: widget.onSecondaryTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _hovered
              ? widget.hoverColor ?? Theme.of(context).hoverColor
              : null,
          borderRadius: widget.borderRadius,
        ),
        child: widget.child,
      ),
    ),
  );
}
