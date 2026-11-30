import 'dart:ui' show Size;

import 'package:excellium_app/bootstrap/fractional_scale.dart';
import 'package:flutter_test/flutter_test.dart';

/// L'échelle fractionnaire de l'écran sous Linux : à quelle échelle dessiner,
/// et sur quelle taille. Le reste (protocoles Wayland, affichage) est dans le
/// lanceur et se vérifie à l'écran.
void main() {
  group('échelle de dessin', () {
    test('celle de l\'écran quand GTK en annonce une plus grande', () {
      expect(renderScale(windowScale: 2, preferredScale: 1.5), 1.5);
      expect(renderScale(windowScale: 2, preferredScale: 1.25), 1.25);
      expect(renderScale(windowScale: 3, preferredScale: 2.5), 2.5);
    });

    test('celle de GTK tant que l\'écran n\'a rien annoncé', () {
      expect(renderScale(windowScale: 2, preferredScale: 0), 2);
    });

    test('celle de GTK quand elle est déjà la bonne', () {
      expect(renderScale(windowScale: 1, preferredScale: 1), 1);
      expect(renderScale(windowScale: 2, preferredScale: 2), 2);
    });

    test('jamais plus que celle de GTK : la fenêtre n\'a pas les pixels', () {
      expect(renderScale(windowScale: 1, preferredScale: 1.5), 1);
    });
  });

  group('taille de la fenêtre en points', () {
    test('celle de GTK quand elle tombe sur des pixels entiers', () {
      // 1280 × 720 points, que GTK croit à 200 % : 2560 × 1440 pixels.
      expect(
        fractionalLogicalSize(
          const Size(2560, 1440),
          windowScale: 2,
          scale: 1.5,
        ),
        const Size(1280, 720),
      );
    });

    test('ajustée au pixel entier le plus proche sinon', () {
      // 1281 points à 150 % font 1921,5 pixels : le compositeur en affiche
      // 1922, la fenêtre est donc dessinée sur 1922 pixels, sans bord vide.
      final size = fractionalLogicalSize(
        const Size(2562, 1442),
        windowScale: 2,
        scale: 1.5,
      );
      expect(size.width * 1.5, 1922);
      expect(size.height * 1.5, 1082);
    });

    test('toujours un nombre entier de pixels, proche de la taille de GTK', () {
      for (final scale in [1.25, 1.5, 1.75, 1.2, 2.5]) {
        final windowScale = scale.ceilToDouble();
        for (var points = 300.0; points < 340; points++) {
          final size = fractionalLogicalSize(
            Size(points * windowScale, points * windowScale),
            windowScale: windowScale,
            scale: scale,
          );
          final pixels = size.width * scale;
          expect(pixels, closeTo(pixels.roundToDouble(), 1e-9));
          expect((size.width - points).abs(), lessThanOrEqualTo(0.5 / scale));
        }
      }
    });
  });
}
