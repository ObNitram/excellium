import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Scale at which to draw a window that GTK believes to be at [windowScale]
/// pixels per point, on a screen that has [preferredScale] of them (0 if the
/// scale of the screen is unknown).
///
/// The window only has the pixels allotted for the scale of GTK: a larger scale
/// is impossible.
double renderScale({
  required double windowScale,
  required double preferredScale,
}) => preferredScale > 0 && preferredScale < windowScale
    ? preferredScale
    : windowScale;

/// Size in points, when drawn at [scale], of a window of [physicalSize] pixels
/// at the scale of GTK.
///
/// This is its size in GTK points, adjusted to cover a whole number of screen
/// pixels. The runner rounds in the same way (`fractional_scale.cc`), as
/// required by the `wp_fractional_scale_v1` protocol.
Size fractionalLogicalSize(
  Size physicalSize, {
  required double windowScale,
  required double scale,
}) {
  double side(double pixels) =>
      (pixels / windowScale * scale).roundToDouble() / scale;
  return Size(side(physicalSize.width), side(physicalSize.height));
}

/// Draws the application at the actual scale of the screen when it is not an
/// integer (125 %, 150 %…), on Linux with Wayland.
///
/// GTK 3, on which Flutter for Linux relies, only knows integer scales: on a
/// 150 % screen, it reports 200 %. Flutter then draws two pixels per point and
/// the compositor shrinks the image, which makes everything blurry: no line can
/// be one pixel wide.
///
/// The runner (`linux/runner/fractional_scale.cc`) asks the compositor for the
/// actual scale and passes it on here. The application is then laid out and
/// drawn at that scale, in the top left corner of the image Flutter believes it
/// has to fill, and the runner only displays that part, pixel for pixel.
///
/// On other platforms, or if the runner reports nothing, everything behaves as
/// with [WidgetsFlutterBinding].
class FractionalScaleBinding extends WidgetsFlutterBinding {
  /// Creates the binding if there is none yet, like
  /// [WidgetsFlutterBinding.ensureInitialized].
  static WidgetsBinding ensureInitialized() {
    if (_instance == null) FractionalScaleBinding();
    return WidgetsBinding.instance;
  }

  static FractionalScaleBinding? _instance;

  static const _channel = MethodChannel('excellium/fractional_scale');

  /// Reported by the runner; 0 until it has said anything.
  final _preferredScale = ValueNotifier<double>(0);

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'preferredScaleChanged') {
        _setPreferredScale(call.arguments);
      }
    });
    // Without a listening runner (other platform), the call fails and the scale
    // remains unknown.
    _channel
        .invokeMethod<Object?>('preferredScale')
        .then(_setPreferredScale, onError: (Object _) {});
  }

  void _setPreferredScale(Object? scale) {
    final value = scale is double && scale.isFinite && scale > 0 ? scale : 0.0;
    if (value == _preferredScale.value) return;
    _preferredScale.value = value;
    handleMetricsChanged();
  }

  double _scaleOf(ui.FlutterView view) => renderScale(
    windowScale: view.devicePixelRatio,
    preferredScale: _preferredScale.value,
  );

  @override
  void handleMetricsChanged() {
    _describeFrames();
    super.handleMetricsChanged();
  }

  /// Tells the runner how the next frames will be made: their size, the scale
  /// of GTK, and the one at which they are actually drawn.
  void _describeFrames() {
    final view = platformDispatcher.implicitView;
    if (view == null || _preferredScale.value <= 0) return;
    _channel.invokeMethod<void>('setFrame', [
      view.physicalSize.width.round(),
      view.physicalSize.height.round(),
      view.devicePixelRatio.round(),
      _scaleOf(view),
    ]).ignore();
  }

  @override
  ViewConfiguration createViewConfigurationFor(RenderView renderView) {
    final view = renderView.flutterView;
    final scale = _scaleOf(view);
    final physical = BoxConstraints.fromViewConstraints(
      view.physicalConstraints,
    );
    if (scale == view.devicePixelRatio || !physical.isTight) {
      return super.createViewConfigurationFor(renderView);
    }
    return ViewConfiguration(
      // The image keeps the size Flutter expects; only its top left part is
      // drawn.
      physicalConstraints: physical,
      logicalConstraints: BoxConstraints.tight(
        fractionalLogicalSize(
          physical.biggest,
          windowScale: view.devicePixelRatio,
          scale: scale,
        ),
      ),
      devicePixelRatio: scale,
    );
  }

  // Widgets read the scale and the size of the window in MediaQuery, which
  // Flutter fills from GTK: they are corrected there.
  @override
  Widget wrapWithDefaultView(Widget rootWidget) => super.wrapWithDefaultView(
    ValueListenableBuilder<double>(
      valueListenable: _preferredScale,
      builder: (context, _, child) {
        final view = View.of(context);
        final scale = _scaleOf(view);
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: scale == view.devicePixelRatio
              ? data
              : data.copyWith(
                  devicePixelRatio: scale,
                  size: fractionalLogicalSize(
                    view.physicalSize,
                    windowScale: view.devicePixelRatio,
                    scale: scale,
                  ),
                ),
          child: child!,
        );
      },
      child: rootWidget,
    ),
  );
}
