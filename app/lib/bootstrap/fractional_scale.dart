import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Échelle à laquelle dessiner une fenêtre que GTK croit à [windowScale]
/// pixels par point, sur un écran qui en compte [preferredScale] (0 si
/// l'échelle de l'écran est inconnue).
///
/// La fenêtre n'a que les pixels prévus pour l'échelle de GTK : une échelle
/// plus grande est impossible.
double renderScale({
  required double windowScale,
  required double preferredScale,
}) => preferredScale > 0 && preferredScale < windowScale
    ? preferredScale
    : windowScale;

/// Taille en points d'une fenêtre de [physicalSize] pixels à l'échelle de
/// GTK, quand elle est dessinée à [scale].
///
/// C'est sa taille en points de GTK, ajustée pour couvrir un nombre entier de
/// pixels de l'écran. Le lanceur fait le même arrondi (`fractional_scale.cc`),
/// comme le veut le protocole `wp_fractional_scale_v1`.
Size fractionalLogicalSize(
  Size physicalSize, {
  required double windowScale,
  required double scale,
}) {
  double side(double pixels) =>
      (pixels / windowScale * scale).roundToDouble() / scale;
  return Size(side(physicalSize.width), side(physicalSize.height));
}

/// Dessine l'application à l'échelle réelle de l'écran quand elle n'est pas
/// entière (125 %, 150 %…), sous Linux avec Wayland.
///
/// GTK 3, sur lequel repose Flutter pour Linux, ne connaît que les échelles
/// entières : sur un écran à 150 %, il annonce 200 %. Flutter dessine alors
/// deux pixels par point et le compositeur réduit l'image, ce qui rend tout
/// flou : aucun trait ne peut faire un pixel.
///
/// Le lanceur (`linux/runner/fractional_scale.cc`) demande l'échelle réelle au
/// compositeur et la transmet ici. L'application est alors mise en page et
/// dessinée à cette échelle, dans le coin haut gauche de l'image que Flutter
/// croit devoir remplir, et le lanceur n'affiche que cette partie, pixel pour
/// pixel.
///
/// Sur les autres plateformes, ou si le lanceur n'annonce rien, tout se passe
/// comme avec [WidgetsFlutterBinding].
class FractionalScaleBinding extends WidgetsFlutterBinding {
  /// Crée la liaison si aucune n'existe encore, comme
  /// [WidgetsFlutterBinding.ensureInitialized].
  static WidgetsBinding ensureInitialized() {
    if (_instance == null) FractionalScaleBinding();
    return WidgetsBinding.instance;
  }

  static FractionalScaleBinding? _instance;

  static const _channel = MethodChannel('excellium/fractional_scale');

  /// Échelle de l'écran annoncée par le lanceur ; 0 tant qu'il n'a rien dit.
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
    // Sans lanceur à l'écoute (autre plateforme), l'appel échoue : l'échelle
    // reste inconnue.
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

  /// Dit au lanceur comment seront faites les prochaines images : leur taille,
  /// l'échelle de GTK, et celle à laquelle elles sont vraiment dessinées.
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
      // L'image garde la taille que Flutter attend ; seule sa partie haute
      // gauche est dessinée.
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

  // Les widgets lisent l'échelle et la taille de la fenêtre dans MediaQuery,
  // que Flutter remplit d'après GTK : on les y corrige.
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
