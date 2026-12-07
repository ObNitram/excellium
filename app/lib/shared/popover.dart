import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'app_icons.dart';
import 'app_ink_well.dart';
import 'pixel_lines.dart';

/// A button that opens a floating panel below it.
///
/// Unlike a menu, the panel can hold any content (checkboxes, input fields) and
/// stays open while it is being used. It is closed by a click outside, by
/// Escape or by calling `close`.
///
/// The click that closes it is not swallowed: it also acts where it lands, as
/// in a spreadsheet. Clicking a cell closes the panel and selects the cell;
/// clicking another button closes the panel and opens its own.
class Popover extends StatefulWidget {
  const Popover({
    super.key,
    required this.anchorBuilder,
    required this.panelBuilder,
    this.width = 280,
    this.height,
    this.above = false,
    this.dx = 0,
    this.controller,
    this.opensLeftOfEnclosingPanel = false,
    this.opensBesideEnclosingPanel = false,
  }) : assert(!opensLeftOfEnclosingPanel || !opensBesideEnclosingPanel);

  /// To open the panel from elsewhere than its button.
  final PopoverController? controller;

  /// `toggle` opens or closes the panel.
  final Widget Function(BuildContext context, VoidCallback toggle, bool isOpen)
  anchorBuilder;

  /// `close` closes the panel.
  final Widget Function(BuildContext context, VoidCallback close) panelBuilder;

  final double width;

  /// When known in advance, the panel opens above the button if there is no
  /// room below. Unused by a panel opened by [PopoverController.openAt] or
  /// [PopoverController.openBelow], which is measured instead.
  final double? height;

  /// Between the edge of the panel and its content.
  static const double padding = 6;

  /// For a button placed at the bottom of the window.
  final bool above;

  /// Horizontal offset from the button: the menu of a column is aligned on the
  /// left edge of the column, not on its arrow.
  final double dx;

  /// Opens against the left edge of the panel that holds the button, instead
  /// of under the button: the detail of a panel at the right of the window. It
  /// is aligned on the edge of that panel nearest to its own button, and grows
  /// away from it, up to the edge of the window. In a window too narrow for
  /// both, it covers that panel as much as needed.
  final bool opensLeftOfEnclosingPanel;

  /// Like [opensLeftOfEnclosingPanel], but against the right edge of that
  /// panel when the window has room there: a panel that completes the other
  /// one, both in view (the units of a quantity, next to the types of a
  /// column). Without such a panel, it opens below its button.
  ///
  /// Once a panel of the cascade has gone to the left, the next ones go left
  /// too, as submenus do: on the right, they would land on the panel before.
  final bool opensBesideEnclosingPanel;

  @override
  State<Popover> createState() => _PopoverState();
}

/// Opens the panel of a [Popover] from elsewhere than its button: a right
/// click on what the button belongs to, for example.
class PopoverController {
  _PopoverState? _popover;

  /// Opens the panel, or closes it when it is open. Does nothing while no
  /// [Popover] is given this controller.
  void toggle() => _popover?._toggle();

  /// Opens the panel where the pointer is, in the coordinates of the window,
  /// rather than under its button: the menu of a right click. Above the
  /// pointer when the window has no room below.
  void openAt(Offset globalPosition) =>
      _popover?._openNextTo(globalPosition & Size.zero);

  /// Opens the panel below [globalRect], in the coordinates of the window,
  /// rather than under its button: what was clicked has no [Popover] of its
  /// own. Above [globalRect] when the window has no room below.
  void openBelow(Rect globalRect) => _popover?._openNextTo(globalRect);
}

class _PopoverState extends State<Popover> {
  static const double _largestHeight = 520;

  /// Between the panel and its button.
  static const double _gap = 4;

  /// Between the panel and the edge of the window.
  static const double _windowMargin = 8;

  /// Both sides of the border of the panel.
  static const double _frame = 2;

  final _controller = OverlayPortalController();

  /// The panels opened beside this one align on its frame.
  final _panelKey = GlobalKey();

  /// The panels opened beside this one grow the same way.
  bool _panelIsAboveItsButton = false;

  /// The panels opened beside this one go left too.
  bool _panelIsLeftOfEnclosingPanel = false;

  final _scope = FocusScopeNode(debugLabel: 'Panneau');

  /// Gets the focus back on closing (the field of the edit bar, for example).
  FocusNode? _previouslyFocusedNode;

  /// Set when this button lies inside another panel (the calendar of a date
  /// filter, in the menu of a column).
  _PopoverState? _enclosingPopover;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enclosingPopover = _PopoverScope.of(context);
  }

  void _toggle() => _controller.isShowing ? _close() : _open();

  /// In the coordinates of the window, empty for a pointer; `null` when the
  /// panel is attached to its button.
  Rect? _openedNextTo;

  /// Opens the panel next to [globalRect], or moves it there when it is open.
  void _openNextTo(Rect globalRect) {
    if (_controller.isShowing) {
      setState(() => _openedNextTo = globalRect);
    } else {
      _open(nextTo: globalRect);
    }
  }

  void _open({Rect? nextTo}) {
    _openedNextTo = nextTo;
    _previouslyFocusedNode = FocusManager.instance.primaryFocus;
    setState(_controller.show);
    // The panel takes the focus, so that Escape closes it even if it holds no
    // field, and even if the screen already had the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.isShowing) _scope.requestFocus();
    });
  }

  void _close() {
    if (!_controller.isShowing) return;
    setState(_controller.hide);
    final previous = _previouslyFocusedNode;
    _previouslyFocusedNode = null;
    if (previous != null && previous.context != null && _scope.hasFocus) {
      previous.requestFocus();
    }
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._popover = this;
  }

  @override
  void didUpdateWidget(Popover old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    if (old.controller?._popover == this) old.controller?._popover = null;
    widget.controller?._popover = this;
  }

  @override
  void dispose() {
    if (widget.controller?._popover == this) {
      widget.controller?._popover = null;
    }
    _scope.dispose();
    super.dispose();
  }

  /// A click in this panel is also a click in those that contain it: it must
  /// not close them.
  Widget _insideEnclosingPopovers(Widget panel) {
    var child = panel;
    for (
      var parent = _enclosingPopover;
      parent != null;
      parent = parent._enclosingPopover
    ) {
      child = TapRegion(groupId: parent, child: child);
    }
    return child;
  }

  /// False if the panel would also overflow at the top.
  bool _lacksRoomBelow(Rect button, Size window) {
    final height = widget.height;
    if (height == null) return false;
    // 4 px of gap with the button, 8 px with the edge of the window, and the 2
    // px of the frame.
    final needed = height + 14;
    return button.bottom + needed > window.height && button.top - needed >= 0;
  }

  /// Nothing covers the rest of the screen: a click outside the panel and its
  /// button closes it, and still reaches its target.
  Widget _buildPanel(Size largestSize) => _insideEnclosingPopovers(
    TapRegion(
      groupId: this,
      onTapOutside: (_) => _close(),
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        // The panel takes the focus on opening, so that Escape
        // closes it even if it holds no input field.
        child: FocusScope(
          node: _scope,
          autofocus: true,
          child: KeyedSubtree(
            key: _panelKey,
            child: Container(
              key: const Key('popover-panel'),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.headerLine),
                boxShadow: AppShadows.panel,
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: largestSize.width,
                    maxWidth: largestSize.width,
                    maxHeight: largestSize.height,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(Popover.padding),
                    child: _PopoverScope(
                      state: this,
                      child: Builder(
                        builder: (context) =>
                            widget.panelBuilder(context, _close),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The panel of [enclosing] is already laid out: the button of this one lies
  /// in it.
  Widget _buildBesideEnclosingPanel(
    _PopoverState enclosing,
    Rect button,
    Size window,
  ) {
    final enclosingRect =
        _enclosingPanelRect(enclosing, button) ?? Offset.zero & window;
    final above = enclosing._panelIsAboveItsButton;
    _panelIsAboveItsButton = above;
    final width = math.min(
      widget.width,
      math.max(0.0, window.width - 2 * _windowMargin - _frame),
    );
    final height = math.max(
      0.0,
      (above ? enclosingRect.bottom : window.height - enclosingRect.top) -
          _windowMargin -
          _frame,
    );
    final left = enclosingRect.right + _gap;
    final fitsOnTheRight =
        left + _frame + width <= window.width - _windowMargin;
    final shiftToStayInWindow = math.max(
      0.0,
      _windowMargin - (enclosingRect.left - _gap - _frame - width),
    );
    final onTheRight =
        widget.opensBesideEnclosingPanel &&
        fitsOnTheRight &&
        !enclosing._panelIsLeftOfEnclosingPanel;
    _panelIsLeftOfEnclosingPanel = !onTheRight;
    return Stack(
      children: [
        Positioned(
          left: onTheRight ? left : null,
          right: onTheRight
              ? null
              : window.width -
                    (enclosingRect.left - _gap + shiftToStayInWindow),
          top: above ? null : enclosingRect.top,
          bottom: above ? window.height - enclosingRect.bottom : null,
          child: _buildPanel(Size(width, height)),
        ),
      ],
    );
  }

  /// Found from the [button] of this panel, which lies in it, in the same
  /// coordinates.
  Rect? _enclosingPanelRect(_PopoverState enclosing, Rect button) {
    final enclosingPanel = enclosing._panelKey.currentContext
        ?.findRenderObject();
    final buttonBox = context.findRenderObject();
    if (enclosingPanel is! RenderBox ||
        !enclosingPanel.hasSize ||
        buttonBox is! RenderBox) {
      return null;
    }
    final buttonInPanel = buttonBox.localToGlobal(
      Offset.zero,
      ancestor: enclosingPanel,
    );
    return (button.topLeft - buttonInPanel) & enclosingPanel.size;
  }

  Widget _buildBelowButton(Rect button, Size window) {
    final left = button.left + widget.dx;
    final width = math.min(
      widget.width,
      math.max(0.0, window.width - 2 * _windowMargin - _frame),
    );
    // Near the right edge of the window, the panel is aligned on the right of
    // the button to stay entirely visible.
    final toLeft = left + width > window.width - _windowMargin;
    final above = widget.above || _lacksRoomBelow(button, window);
    final roomAbove = button.top - _gap - _windowMargin - _frame;
    final height = above
        ? math.min(_largestHeight, math.max(0.0, roomAbove))
        : _largestHeight;
    _panelIsAboveItsButton = above;
    return Stack(
      children: [
        Positioned(
          left: toLeft ? null : left,
          right: toLeft ? window.width - button.right : null,
          // The mockup opens its panels 4 px below the button (34 px below the
          // top of a 28 px button).
          top: above ? null : button.bottom + _gap,
          bottom: above ? window.height - (button.top - _gap) : null,
          child: _buildPanel(Size(width, height)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Placed from the frame of the button rather than by a
    // CompositedTransformFollower: a tooltip in the panel (a color, a unit)
    // places itself this way too, and Flutter refuses to under a follower.
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _controller,
      overlayChildBuilder: (overlayContext, layout) {
        final window = layout.overlaySize;
        final button = MatrixUtils.transformRect(
          layout.childPaintTransform,
          Offset.zero & layout.childSize,
        );
        if (_enclosingPopover case final enclosing?
            when widget.opensLeftOfEnclosingPanel ||
                widget.opensBesideEnclosingPanel) {
          return _buildBesideEnclosingPanel(enclosing, button, window);
        }
        // A menu opened by a right click is where the pointer was, the panel
        // of something without a Popover of its own next to it: in the
        // coordinates of the window, which the overlay covers.
        if (_openedNextTo case final target?) {
          return CustomSingleChildLayout(
            delegate: _NextToTargetLayout(
              target,
              onPlaced: (above) => _panelIsAboveItsButton = above,
            ),
            child: _buildPanel(
              Size(
                math.min(
                  widget.width,
                  math.max(0.0, window.width - 2 * _windowMargin - _frame),
                ),
                math.min(
                  _largestHeight,
                  math.max(0.0, window.height - 2 * _windowMargin - _frame),
                ),
              ),
            ),
          );
        }
        return _buildBelowButton(button, window);
      },
      // The button is part of the panel: clicking it closes the panel,
      // without counting as a click outside.
      //
      // Neither for an input field: otherwise, on desktop, it would give up
      // the focus before the panel has noted whom to give it back to.
      child: TextFieldTapRegion(
        child: TapRegion(
          groupId: this,
          child: widget.anchorBuilder(context, _toggle, _controller.isShowing),
        ),
      ),
    );
  }
}

/// Places a panel below [target], or above it when the window has no room
/// below, from the height the panel takes once laid out: the panel of a new
/// row has a title field or not. To the left of [target] near the right edge of
/// the window.
class _NextToTargetLayout extends SingleChildLayoutDelegate {
  _NextToTargetLayout(this.target, {required this.onPlaced});

  /// In the coordinates of the window; empty for a pointer.
  final Rect target;

  /// Told whether the panel went above [target].
  final ValueChanged<bool> onPlaced;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size window, Size panel) {
    const margin = _PopoverState._windowMargin;
    final left = target.left + panel.width + margin > window.width
        ? target.right - panel.width
        : target.left;
    final fitsBelow = target.bottom + panel.height + margin <= window.height;
    final above = !fitsBelow && target.top - panel.height >= margin;
    onPlaced(above);
    final top = above ? target.top - panel.height : target.bottom;
    return Offset(
      math.max(margin, left),
      // Neither below nor above: as low as the window lets it.
      math.max(margin, math.min(top, window.height - margin - panel.height)),
    );
  }

  @override
  bool shouldRelayout(_NextToTargetLayout old) => target != old.target;
}

class _PopoverScope extends InheritedWidget {
  const _PopoverScope({required this.state, required super.child});

  final _PopoverState state;

  static _PopoverState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PopoverScope>()?.state;

  @override
  bool updateShouldNotify(_PopoverScope old) => state != old.state;
}

/// To the right of a panel title ("Tout afficher", "Effacer").
class PanelAction extends StatelessWidget {
  const PanelAction({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 24),
        maximumSize: const Size(double.infinity, 24),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

class PanelTitle extends StatelessWidget {
  const PanelTitle(this.text, {super.key, this.trailing});

  final String text;

  /// The title keeps the same height with or without it, so that it does not
  /// move when the action appears.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // Same padding as the mockup: 8 px above and 6 px below a title alone; a
    // title with an action is centered on 28 px.
    return Container(
      constraints: const BoxConstraints(minHeight: 28),
      padding: trailing == null
          ? const EdgeInsets.fromLTRB(10, 8, 10, 6)
          : const EdgeInsets.fromLTRB(10, 2, 4, 2),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: AppText.panelTitle)),
          ?trailing,
        ],
      ),
    );
  }
}

class PanelNote extends StatelessWidget {
  const PanelNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Text(text, style: AppText.help),
  );
}

class PanelItem extends StatelessWidget {
  const PanelItem({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.danger = false,
    this.trailing,
    this.height = 36,
    this.radius = 6,
    this.labelPrefix,
    this.iconSize = 16,
  });

  final String label;

  /// `null` disables the item.
  final VoidCallback? onTap;
  final AppIconData? icon;

  /// 10 for an arrow, drawn on a smaller grid.
  final double iconSize;
  final bool selected;
  final bool danger;
  final Widget? trailing;

  /// 36 px for a choice, 38 px for an action of the column menu.
  final double height;

  /// 0 for the actions of the column menu, which run from edge to edge.
  final double radius;

  /// Beginning of the label, in gray ("Type : ").
  final String? labelPrefix;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = !enabled
        ? AppColors.textMuted
        : danger
        ? AppColors.danger
        : (selected ? AppColors.accent : AppColors.text);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      child: Material(
        color: selected ? AppColors.accentTint : Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                if (icon != null) ...[
                  AppIcon(
                    icon!,
                    size: iconSize,
                    color: selected || danger ? color : AppColors.textMuted,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (labelPrefix != null)
                          TextSpan(
                            text: labelPrefix,
                            style: const TextStyle(color: AppColors.textMuted),
                          ),
                        TextSpan(text: label),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: color,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                ?trailing,
                if (selected && trailing == null)
                  AppIcon(AppIcons.check, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PanelDivider extends StatelessWidget {
  const PanelDivider({super.key});

  @override
  Widget build(BuildContext context) => const LinedBox(
    height: 1,
    edges: [Edges(bottom: Line(AppColors.gridLine))],
  );
}

/// Bordered button of the view bar, used as the anchor of a panel.
class BarButton extends StatelessWidget {
  const BarButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.strong = false,
    this.dropdown = true,
    this.prefix,
    this.accent = false,
  });

  final String label;
  final VoidCallback onPressed;
  final AppIconData? icon;

  /// Bold label (the button of the views).
  final bool strong;
  final bool dropdown;

  /// Beginning of the label, in gray and with a normal weight ("Vue : ").
  final String? prefix;

  /// Border and text in the accent color.
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final color = accent ? AppColors.accent : AppColors.text;
    return Semantics(
      button: true,
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: accent ? AppColors.accent : AppColors.fieldBorder,
          ),
        ),
        child: AppInkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: AppSizes.smallControl,
            padding: EdgeInsets.symmetric(horizontal: accent ? 10 : 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  AppIcon(icon!, size: 14, color: color),
                  const SizedBox(width: 6),
                ],
                Text.rich(
                  TextSpan(
                    children: [
                      if (prefix != null)
                        TextSpan(
                          text: prefix,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      TextSpan(text: label),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    color: color,
                    fontWeight: strong || accent
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
                ),
                if (dropdown) ...[
                  const SizedBox(width: 6),
                  AppIcon(AppIcons.chevronDown, size: 10, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
