import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Traits nets, calés sur les pixels de l'écran.
///
/// Sur un écran réglé à 125 % ou 150 %, un trait de 1 point fait 1,25 ou
/// 1,5 pixel : Flutter l'étale alors sur deux pixels, dont l'un plus pâle.
/// Un navigateur, lui, arrondit l'épaisseur d'une bordure à un nombre entier
/// de pixels. Ces traits font de même : 1 point donne 1 pixel, d'une seule
/// couleur, quelle que soit l'échelle de l'écran ou le zoom.
///
/// L'épaisseur ne suffit pas : un trait d'un pixel posé entre deux pixels est
/// étalé sur les deux. Impeller, le moteur de rendu de Flutter, lisse toujours
/// les bords, même avec `isAntiAlias = false`. La position est donc calée
/// aussi, à deux moments :
///
/// - au dessin ([Lined]) : chaque bord est ramené au pixel le plus proche ;
/// - à la mise en page ([PixelScale.snap], [PixelHeight],
///   [PixelScrollController]) : ce qui est dans une liste garde son image
///   quand il se déplace, sans être redessiné. Les tailles et le défilement
///   doivent donc faire un nombre entier de pixels, sinon l'image calée au
///   dessin se retrouverait entre deux pixels.

/// Lisse les traits et les fonds même sous Skia, pour que les tests voient un
/// bord mal calé : sans lissage, Skia le dessinerait net quand même, alors
/// qu'Impeller l'étale.
@visibleForTesting
bool debugSmoothLines = false;

/// Arrondi au pixel. À mi-chemin, une poussière de calcul ne doit pas donner
/// un pixel de différence entre un en-tête et sa colonne.
double _roundPixels(double pixels) => (pixels + 0.5 + 1e-4).floorToDouble();

/// Nombre de pixels de l'écran par point, zoom de la feuille compris.
class PixelScale extends InheritedWidget {
  const PixelScale({super.key, required this.scale, required super.child});

  final double scale;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PixelScale>()?.scale ??
      MediaQuery.devicePixelRatioOf(context);

  /// [points] arrondi à un nombre entier de pixels de l'écran.
  static double snap(BuildContext context, double points) =>
      snapTo(of(context), points);

  /// Comme [snap], pour une échelle déjà connue.
  static double snapTo(double scale, double points) =>
      _roundPixels(points * scale) / scale;

  @override
  bool updateShouldNotify(PixelScale old) => old.scale != scale;
}

/// Un trait : sa couleur et son épaisseur en points.
@immutable
final class Line {
  const Line(this.color, [this.width = 1]);

  final Color color;
  final double width;

  /// Épaisseur en points, arrondie à un nombre entier de pixels (au moins
  /// un), comme une bordure de navigateur.
  double snapped(double scale) {
    final pixels = (width * scale + 0.001).floor();
    return (pixels < 1 ? 1 : pixels) / scale;
  }

  @override
  bool operator ==(Object other) =>
      other is Line && other.color == color && other.width == width;

  @override
  int get hashCode => Object.hash(color, width);
}

/// Les traits des quatre côtés d'un rectangle, tracés à l'intérieur.
@immutable
final class Edges {
  const Edges({this.top, this.right, this.bottom, this.left});

  const Edges.all(Line line)
    : top = line,
      right = line,
      bottom = line,
      left = line;

  final Line? top;
  final Line? right;
  final Line? bottom;
  final Line? left;

  @override
  bool operator ==(Object other) =>
      other is Edges &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left;

  @override
  int get hashCode => Object.hash(top, right, bottom, left);
}

/// Traits d'une cellule de la grille : à droite et en bas.
const gridCellEdges = Edges(
  right: Line(AppColors.gridLine),
  bottom: Line(AppColors.gridLine),
);

/// Traits d'un en-tête de ligne ou de colonne : à droite et en bas, plus
/// foncés.
const headerEdges = Edges(
  right: Line(AppColors.headerLine),
  bottom: Line(AppColors.headerLine),
);

/// Cadre de 2 points de la cellule ou de la case sélectionnée.
const selectionFrame = Edges.all(Line(AppColors.accent, 2));

/// Cadre de la cellule dont la saisie vient d'être refusée.
const refusedFrame = Edges.all(Line(AppColors.danger, 2));

/// Dessine des traits nets par-dessus [child], sans prendre de place, et
/// éventuellement un fond [color] dessous.
///
/// Les couches de [edges] sont tracées dans l'ordre : la dernière (le cadre
/// de sélection, par exemple) recouvre les précédentes. Le fond est calé
/// comme les traits : sinon, celui d'une cellule déborderait à moitié sur le
/// trait de sa voisine et le pâlirait.
class Lined extends SingleChildRenderObjectWidget {
  const Lined({super.key, required this.edges, super.child, this.color});

  final List<Edges> edges;
  final Color? color;

  @override
  RenderLined createRenderObject(BuildContext context) =>
      RenderLined(edges: edges, color: color, scale: PixelScale.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderLined renderObject) =>
      renderObject
        ..edges = edges
        ..color = color
        ..scale = PixelScale.of(context);
}

/// Dessine le fond et les traits d'un [Lined], calés sur les pixels.
class RenderLined extends RenderProxyBox {
  RenderLined({
    required this._edges,
    required this._color,
    required this._scale,
  });

  List<Edges> _edges;
  set edges(List<Edges> value) {
    if (listEquals(value, _edges)) return;
    _edges = value;
    markNeedsPaint();
  }

  Color? _color;
  set color(Color? value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  // Le dessin dépend de l'échelle : quand elle change, il est à refaire,
  // même si rien d'autre n'a bougé.
  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsPaint();
  }

  // Un fond reçoit les clics, comme celui d'un Container.
  @override
  bool hitTestSelf(Offset position) => _color != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final (box, scaleX, scaleY) = _onPixels(offset);
    if (_color case final color?) _fill(context.canvas, box, color);
    super.paint(context, offset);
    for (final layer in _edges) {
      void draw(Line? line, double scale, Rect Function(double width) rect) {
        if (line == null) return;
        _fill(context.canvas, rect(line.snapped(scale)), line.color);
      }

      draw(
        layer.top,
        scaleY,
        (w) => Rect.fromLTRB(box.left, box.top, box.right, box.top + w),
      );
      draw(
        layer.bottom,
        scaleY,
        (w) => Rect.fromLTRB(box.left, box.bottom - w, box.right, box.bottom),
      );
      draw(
        layer.left,
        scaleX,
        (w) => Rect.fromLTRB(box.left, box.top, box.left + w, box.bottom),
      );
      draw(
        layer.right,
        scaleX,
        (w) => Rect.fromLTRB(box.right - w, box.top, box.right, box.bottom),
      );
    }
  }

  /// Le rectangle à dessiner en [offset], dont chaque bord est ramené au
  /// pixel de l'écran le plus proche, et le nombre de pixels par point en
  /// largeur et en hauteur. Deux boîtes voisines partagent un bord : il est
  /// arrondi pareil des deux côtés, sans trou ni recouvrement.
  (Rect, double, double) _onPixels(Offset offset) {
    final rect = offset & size;
    // De cette boîte aux pixels de l'écran : tout ce qui la déplace ou
    // l'agrandit (défilement, zoom, animation), puis l'échelle de l'écran,
    // que porte la racine.
    final root = owner!.rootNode;
    final toRoot = getTransformTo(null);
    final toScreen =
        (root is RenderView
                ? (root.configuration.toMatrix()..multiply(toRoot))
                : toRoot)
            .storage;
    final scaleX = toScreen[0];
    final scaleY = toScreen[5];
    // Boîte tournée ou aplatie : rien à caler.
    if (toScreen[1] != 0 || toScreen[4] != 0 || scaleX <= 0 || scaleY <= 0) {
      return (rect, _scale, _scale);
    }
    double snap(double start, double origin, double scale, double points) =>
        start + (_roundPixels(origin + points * scale) - origin) / scale;
    return (
      Rect.fromLTRB(
        snap(offset.dx, toScreen[12], scaleX, 0),
        snap(offset.dy, toScreen[13], scaleY, 0),
        snap(offset.dx, toScreen[12], scaleX, size.width),
        snap(offset.dy, toScreen[13], scaleY, size.height),
      ),
      scaleX,
      scaleY,
    );
  }

  static void _fill(Canvas canvas, Rect rect, Color color) => canvas.drawRect(
    rect,
    Paint()
      ..color = color
      ..isAntiAlias = debugSmoothLines,
  );
}

/// Trait vertical de [height] points, net.
class VLine extends StatelessWidget {
  const VLine({super.key, required this.color, required this.height});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Lined(
    edges: [Edges(left: Line(color))],
    child: SizedBox(
      width: Line(color).snapped(PixelScale.of(context)),
      height: height,
    ),
  );
}

/// Arrondit la hauteur de [child] au nombre de pixels supérieur : ce qui est
/// dessous commence alors sur un pixel entier.
class PixelHeight extends SingleChildRenderObjectWidget {
  const PixelHeight({super.key, required Widget super.child});

  @override
  RenderPixelHeight createRenderObject(BuildContext context) =>
      RenderPixelHeight(PixelScale.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderPixelHeight renderObject,
  ) => renderObject.scale = PixelScale.of(context);
}

/// Met en page un [PixelHeight].
class RenderPixelHeight extends RenderProxyBox {
  RenderPixelHeight(this._scale);

  double _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsLayout();
  }

  double _ceil(double height) =>
      (height * _scale - 1e-3).ceilToDouble() / _scale;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _ceil(super.computeMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _ceil(super.computeMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final size = super.computeDryLayout(constraints);
    return constraints.constrain(Size(size.width, _ceil(size.height)));
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    final height = _ceil(child.size.height);
    if (height != child.size.height && height <= constraints.maxHeight) {
      // La hauteur arrondie est donnée comme un minimum, pas comme une taille
      // imposée : avec une taille imposée, l'enfant ne préviendrait plus
      // quand son contenu change de hauteur, et la barre ne grandirait plus.
      child.layout(
        constraints.copyWith(minHeight: height),
        parentUsesSize: true,
      );
    }
    size = constraints.constrain(
      Size(child.size.width, _ceil(child.size.height)),
    );
  }
}

/// Défilement qui s'arrête toujours sur un nombre entier de pixels.
class PixelScrollController extends ScrollController {
  PixelScrollController({super.initialScrollOffset, super.onAttach});

  /// Pixels de l'écran par point, à tenir à jour : `PixelScale.of(context)`.
  double scale = 1;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _PixelScrollPosition(
    controller: this,
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
  );
}

class _PixelScrollPosition extends ScrollPositionWithSingleContext {
  _PixelScrollPosition({
    required this.controller,
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
  });

  final PixelScrollController controller;

  /// Ce que l'arrondi a retiré au dernier déplacement. Un pavé tactile envoie
  /// des déplacements de moins d'un demi-pixel : sans report, ils seraient
  /// tous arrondis à zéro et rien ne défilerait.
  double _rest = 0;

  double _snap(double value) {
    final snapped = PixelScale.snapTo(controller.scale, value);
    // L'arrondi ne doit pas, à lui seul, sortir des limites.
    if (value >= minScrollExtent && value <= maxScrollExtent) {
      return snapped.clamp(minScrollExtent, maxScrollExtent);
    }
    return snapped;
  }

  @override
  double setPixels(double newPixels) {
    if (!hasContentDimensions) return super.setPixels(newPixels);
    final snapped = _snap(newPixels);
    _rest = newPixels - snapped;
    return super.setPixels(snapped);
  }

  @override
  void forcePixels(double value) {
    if (!hasContentDimensions) return super.forcePixels(value);
    final snapped = _snap(value);
    _rest = value - snapped;
    super.forcePixels(snapped);
  }

  @override
  void applyUserOffset(double delta) => super.applyUserOffset(delta - _rest);

  @override
  void pointerScroll(double delta) {
    final total = delta + _rest;
    if (delta != 0 && total.abs() < precisionErrorTolerance) {
      // Le déplacement compense tout juste l'arrondi précédent : on est déjà
      // à la bonne place. Zéro, lui, demanderait d'arrêter le défilement.
      _rest = 0;
      return;
    }
    super.pointerScroll(delta == 0 ? 0 : total);
  }

  // L'échelle ou le contenu a changé : la position d'avant n'est plus
  // forcément sur un pixel entier.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final accepted = super.applyContentDimensions(
      minScrollExtent,
      maxScrollExtent,
    );
    final snapped = _snap(pixels);
    if ((snapped - pixels).abs() < precisionErrorTolerance) return accepted;
    correctPixels(snapped);
    return false;
  }
}

/// Comme un [Container] avec fond et bordures, mais avec des traits nets
/// (voir [Lined]). [width] et [height] sont arrondies au pixel.
class LinedBox extends StatelessWidget {
  const LinedBox({
    super.key,
    this.width,
    this.height,
    this.constraints,
    this.padding,
    this.alignment,
    this.color,
    this.edges = const [],
    this.child,
  });

  final double? width;
  final double? height;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry? alignment;
  final Color? color;
  final List<Edges> edges;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Lined(
    color: color,
    edges: edges,
    child: Container(
      width: _snap(context, width),
      height: _snap(context, height),
      constraints: constraints,
      padding: padding,
      alignment: alignment,
      child: child,
    ),
  );

  static double? _snap(BuildContext context, double? points) =>
      points == null ? null : PixelScale.snap(context, points);
}
