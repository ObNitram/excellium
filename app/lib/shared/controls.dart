import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import 'app_icons.dart';
import 'app_ink_well.dart';
import 'pixel_lines.dart';

/// Square 32 px button of the bars (bold, alignment, clear…). When on, it takes
/// the accent tint.
class IconBtn extends StatelessWidget {
  const IconBtn({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.icon,
    this.child,
    this.on,
    this.size = AppSizes.control,
    this.width,
    this.iconSize = 16,
    this.color = AppColors.textSubtle,
    this.bordered = false,
    this.hoverColor = AppColors.hover,
  }) : assert(icon != null || child != null);

  final String tooltip;
  final VoidCallback? onPressed;
  final AppIconData? icon;

  /// Replaces the icon, for example with the letter "G" of the bold button.
  final Widget? child;

  /// `null` for a plain button, `true` or `false` for a toggle.
  final bool? on;
  final double size;

  /// Wider than high when given; square, of [size], otherwise.
  final double? width;
  final double iconSize;
  final Color color;

  /// With a border on a white background (− and + of the edit bar).
  final bool bordered;
  final Color hoverColor;

  @override
  Widget build(BuildContext context) {
    final lit = on ?? false;
    final fg = onPressed == null
        ? AppColors.disabled
        : (lit ? AppColors.accent : color);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        label: tooltip,
        enabled: onPressed != null,
        excludeSemantics: true,
        child: Material(
          color: lit
              ? AppColors.accentTint16
              : (bordered ? AppColors.surface : Colors.transparent),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: bordered
                ? const BorderSide(color: AppColors.fieldBorder)
                : BorderSide.none,
          ),
          child: AppInkWell(
            onTap: onPressed,
            hoverColor: hoverColor,
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: width ?? size,
              height: size,
              child: Center(
                child: IconTheme.merge(
                  data: IconThemeData(color: fg),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: fg),
                    child: child ?? AppIcon(icon!, size: iconSize, color: fg),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 32 px high button with a label and an arrow, which opens a panel (zoom,
/// font, size, column type).
class DropButton extends StatelessWidget {
  const DropButton({
    super.key,
    required this.tooltip,
    required this.label,
    required this.onPressed,
    this.width,
    this.icon,
    this.color = AppColors.text,
  });

  final String tooltip;
  final String label;
  final VoidCallback onPressed;

  /// Defaults to the width of the label.
  final double? width;
  final AppIconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        // Without this Material, the hover would be painted under the
        // background of the bar.
        child: Material(
          type: MaterialType.transparency,
          child: AppInkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              width: width,
              height: AppSizes.control,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    AppIcon(icon!, size: 14, color: color),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    fit: width == null ? FlexFit.loose : FlexFit.tight,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: color),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const AppIcon(AppIcons.chevronDown, size: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VSeparator extends StatelessWidget {
  const VSeparator({super.key});

  @override
  Widget build(BuildContext context) =>
      const VLine(color: AppColors.headerLine, height: 20);
}

/// Looks like those of the mockup.
class AppCheckbox extends StatelessWidget {
  const AppCheckbox({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: 15,
      height: 15,
      decoration: BoxDecoration(
        color: value ? AppColors.accent : AppColors.surface,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: value ? AppColors.accent : AppColors.fieldBorder,
        ),
      ),
      child: value
          ? const AppIcon(AppIcons.check, size: 13, color: AppColors.surface)
          : null,
    );
    final change = onChanged;
    return Semantics(
      checked: value,
      enabled: change != null,
      child: change == null
          ? box
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => change(!value),
                child: box,
              ),
            ),
    );
  }
}

/// Used by the Boolean cells.
class AppSwitch extends StatelessWidget {
  const AppSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return Semantics(
      toggled: value,
      enabled: change != null,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: change == null ? null : () => change(!value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 30,
            height: 18,
            padding: const EdgeInsets.all(2),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(
              color: value ? AppColors.accent : AppColors.fieldBorder,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Container(
              width: 14,
              height: 14,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CategoryPill extends StatelessWidget {
  const CategoryPill(this.label, {super.key, this.height = 20, this.color});

  final String label;
  final double height;

  /// In 32-bit ARGB; `null` for the default tint.
  final int? color;

  @override
  Widget build(BuildContext context) {
    final background = pillBackground(color);
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textColorOn(background),
        ),
      ),
    );
  }
}

/// The color of a category or of a referenced row where it is not a pill: in
/// a list, before its name.
class ColorDot extends StatelessWidget {
  const ColorDot(this.color, {super.key, this.size = 10});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      // Keeps the lightest colors apart from a white background.
      border: Border.all(color: const Color(0x261C2026)),
    ),
  );
}

/// The background of a pill of [color], in 32-bit ARGB; `null` for the default
/// tint.
Color pillBackground(int? color) =>
    color == null ? AppColors.accentTint : Color(color);

/// White or the color of the text, whichever contrasts more with [background].
Color textColorOn(Color background) {
  final luminance = background.computeLuminance();
  final contrastWithWhite = 1.05 / (luminance + 0.05);
  final contrastWithText =
      (luminance + 0.05) / (AppColors.text.computeLuminance() + 0.05);
  return contrastWithWhite > contrastWithText
      ? AppColors.surface
      : AppColors.text;
}

/// Panel row (displayed columns, search columns, filter values).
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.checked,
    required this.label,
    required this.onChanged,
    this.icon,
    this.detail,
    this.height = 32,
    this.padding = 10,
  });

  final bool checked;
  final String label;
  final ValueChanged<bool> onChanged;
  final AppIconData? icon;
  final String? detail;
  final double height;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return AppInkWell(
      onTap: () => onChanged(!checked),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: height,
        padding: EdgeInsets.symmetric(horizontal: padding),
        child: Row(
          children: [
            AppCheckbox(value: checked, onChanged: onChanged),
            const SizedBox(width: 10),
            if (icon != null) ...[
              AppIcon(icon!, size: 14, color: AppColors.textMuted),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            if (detail != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// On hover, a 3 px accent line signals that it can be dragged, as in the
/// mockup.
class ResizeGrip extends StatefulWidget {
  const ResizeGrip({super.key, required this.vertical, required this.child});

  /// `true` resizes a width (vertical line on the right), `false` a height
  /// (horizontal line at the bottom).
  final bool vertical;
  final Widget child;

  @override
  State<ResizeGrip> createState() => _ResizeGripState();
}

class _ResizeGripState extends State<ResizeGrip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_hover)
            IgnorePointer(
              child: Align(
                alignment: widget.vertical
                    ? Alignment.centerRight
                    : Alignment.bottomCenter,
                child: SizedBox(
                  width: widget.vertical ? 3 : double.infinity,
                  height: widget.vertical ? double.infinity : 3,
                  child: const ColoredBox(color: AppColors.accent),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Frame of the messages that replace a layout ("Aucune colonne de type
/// Date…").
class DashedBox extends StatelessWidget {
  const DashedBox({super.key, required this.child, this.maxWidth = 440});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: CustomPaint(
        painter: _DashedBorder(),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          const Radius.circular(8),
        ),
      );
    final paint = Paint()
      ..color = AppColors.fieldBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    // 3 px dashes separated by 3 px, like the dashed border of a browser.
    for (final metric in outline.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 6) {
        canvas.drawPath(metric.extractPath(d, d + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => false;
}
