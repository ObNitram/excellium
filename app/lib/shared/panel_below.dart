import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Lays out a panel of an overlay under [anchor], aligned on its left edge;
/// above it when the window has no room below.
///
/// The panel of suggestions of a field, which leaves the focus in the field,
/// unlike the panel of a `Popover`.
class PanelBelowLayout extends SingleChildLayoutDelegate {
  PanelBelowLayout(this.anchor);

  /// In the coordinates of the window.
  final Rect anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      panelBelowPosition(anchor: anchor, window: size, panel: childSize);

  @override
  bool shouldRelayout(PanelBelowLayout old) => anchor != old.anchor;
}

/// See [PanelBelowLayout]. Both in the coordinates of the window.
Offset panelBelowPosition({
  required Rect anchor,
  required Size window,
  required Size panel,
}) {
  const gap = 4.0;
  const windowMargin = 8.0;
  final fitsBelow =
      anchor.bottom + gap + panel.height + windowMargin <= window.height;
  final top = fitsBelow ? anchor.bottom + gap : anchor.top - gap - panel.height;
  final left = math.min(anchor.left, window.width - windowMargin - panel.width);
  return Offset(math.max(windowMargin, left), math.max(windowMargin, top));
}
