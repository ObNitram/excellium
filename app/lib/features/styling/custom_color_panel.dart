import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/popover.dart';

/// `1A2B3C`: the red, green and blue of [argb], without its alpha.
String hexCodeOf(int argb) =>
    (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

final _sixHexDigits = RegExp(r'^[0-9a-fA-F]{6}$');

/// The opaque color written `1A2B3C`, `#1A2B3C` or in short `#ABC` (`#AABBCC`);
/// `null` for anything else.
int? colorOfHexCode(String code) {
  var digits = code.trim();
  if (digits.startsWith('#')) digits = digits.substring(1);
  if (digits.length == 3) {
    digits = [for (final digit in digits.split('')) '$digit$digit'].join();
  }
  if (!_sixHexDigits.hasMatch(digits)) return null;
  return 0xFF000000 | int.parse(digits, radix: 16);
}

/// Makes a color that no palette offers: its hue on a strip, then its
/// saturation and brightness on a square, or its hexadecimal code typed in.
class CustomColorPanel extends StatefulWidget {
  const CustomColorPanel({
    super.key,
    required this.title,
    required this.initialColor,
    required this.onApplied,
  });

  final String title;

  /// In 32-bit ARGB.
  final int initialColor;

  /// Receives the opaque color, in 32-bit ARGB.
  final ValueChanged<int> onApplied;

  @override
  State<CustomColorPanel> createState() => _CustomColorPanelState();
}

class _CustomColorPanelState extends State<CustomColorPanel> {
  /// Kept as hue, saturation and brightness rather than as a color: a gray
  /// keeps the hue it had, which adding saturation back brings back.
  late HSVColor _color;

  /// The hexadecimal code, without `#`.
  late final TextEditingController _code;

  int get _argb => _color.toColor().toARGB32();

  bool get _codeIsValid => colorOfHexCode(_code.text) != null;

  @override
  void initState() {
    super.initState();
    _color = HSVColor.fromColor(Color(0xFF000000 | widget.initialColor));
    final code = hexCodeOf(widget.initialColor);
    // Selected, so that typing a code replaces it.
    _code = TextEditingController.fromValue(
      TextEditingValue(
        text: code,
        selection: TextSelection(baseOffset: 0, extentOffset: code.length),
      ),
    );
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _pick(HSVColor color) => setState(() {
    _color = color;
    _code.text = hexCodeOf(_argb);
  });

  /// Follows the code while it is typed, without rewriting it: the cursor
  /// stays where it is.
  void _followCode(String code) => setState(() {
    if (colorOfHexCode(code) case final typed?) {
      _color = HSVColor.fromColor(Color(typed));
    }
  });

  void _apply() {
    if (_codeIsValid) widget.onApplied(_argb);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PanelTitle(widget.title),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SaturationAndBrightnessSquare(
                color: _color,
                onPicked: (saturation, brightness) => _pick(
                  _color.withSaturation(saturation).withValue(brightness),
                ),
              ),
              const SizedBox(height: 12),
              _HueStrip(
                color: _color,
                onPicked: (hue) => _pick(_color.withHue(hue)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: _color.toColor(),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppColors.headerLine),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _codeField()),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _codeIsValid ? _apply : null,
                child: const Text('Appliquer'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _codeField() => SizedBox(
    height: 32,
    child: Semantics(
      label: 'Code hexadécimal',
      child: TextField(
        controller: _code,
        autofocus: true,
        style: AppText.mono.copyWith(fontSize: 13),
        textAlignVertical: TextAlignVertical.center,
        inputFormatters: [
          // A pasted `#1A2B3C` loses its `#`, which the field already shows.
          FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
          LengthLimitingTextInputFormatter(6),
          TextInputFormatter.withFunction(
            (_, typed) => typed.copyWith(text: typed.text.toUpperCase()),
          ),
        ],
        decoration: const InputDecoration(
          prefixText: '#',
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        ),
        onChanged: _followCode,
        onSubmitted: (_) => _apply(),
      ),
    ),
  );
}

/// The saturation grows to the right, the brightness to the top.
class _SaturationAndBrightnessSquare extends StatelessWidget {
  const _SaturationAndBrightnessSquare({
    required this.color,
    required this.onPicked,
  });

  final HSVColor color;

  /// Both between 0 and 1.
  final void Function(double saturation, double brightness) onPicked;

  static const double _height = 140;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      void pickAt(Offset position) => onPicked(
        (position.dx / width).clamp(0.0, 1.0),
        1 - (position.dy / _height).clamp(0.0, 1.0),
      );
      final radius = BorderRadius.circular(6);
      return Semantics(
        label: 'Saturation et luminosité',
        child: MouseRegion(
          cursor: SystemMouseCursors.precise,
          child: GestureDetector(
            onPanDown: (details) => pickAt(details.localPosition),
            onPanUpdate: (details) => pickAt(details.localPosition),
            child: SizedBox(
              width: width,
              height: _height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFFFFFFFF),
                            HSVColor.fromAHSV(1, color.hue, 1, 1).toColor(),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(color: AppColors.headerLine),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xFF000000)],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: color.saturation * width - _Thumb.size / 2,
                    top: (1 - color.value) * _height - _Thumb.size / 2,
                    child: _Thumb(color: color.toColor()),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The hues from red back to red, at full saturation and brightness.
class _HueStrip extends StatelessWidget {
  const _HueStrip({required this.color, required this.onPicked});

  final HSVColor color;

  /// In degrees.
  final ValueChanged<double> onPicked;

  static const double _height = 12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      void pickAt(Offset position) =>
          onPicked((position.dx / width).clamp(0.0, 1.0) * 360);
      return Semantics(
        label: 'Teinte',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onPanDown: (details) => pickAt(details.localPosition),
            onPanUpdate: (details) => pickAt(details.localPosition),
            child: SizedBox(
              width: width,
              height: _height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_height / 2),
                        gradient: LinearGradient(
                          colors: [
                            for (var hue = 0.0; hue <= 360; hue += 60)
                              HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: color.hue / 360 * width - _Thumb.size / 2,
                    top: (_height - _Thumb.size) / 2,
                    child: _Thumb(
                      color: HSVColor.fromAHSV(1, color.hue, 1, 1).toColor(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// White ringed, then shadowed: it stays visible on light and dark colors
/// alike.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.color});

  final Color color;

  static const double size = 14;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFFFFFFF), width: 2),
        boxShadow: const [BoxShadow(color: Color(0x661C2026), blurRadius: 2)],
      ),
    ),
  );
}
