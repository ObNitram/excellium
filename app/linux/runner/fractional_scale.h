#ifndef RUNNER_FRACTIONAL_SCALE_H_
#define RUNNER_FRACTIONAL_SCALE_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Échelle fractionnaire de l'écran (125 %, 150 %…) sous Wayland.
//
// GTK 3 ne connaît que les échelles entières : sur un écran à 150 %, il
// annonce 200 % à Flutter, et le compositeur réduit ensuite l'image, ce qui
// la rend floue. Ce module demande au compositeur l'échelle réelle, la
// transmet à l'application, et affiche pixel pour pixel la partie de l'image
// qu'elle a dessinée à cette échelle. Le côté Dart est dans
// lib/bootstrap/fractional_scale.dart.
//
// Sans Wayland, sans les protocoles nécessaires, ou si Flutter ne présente
// plus ses images comme attendu, le module ne fait rien et l'application
// garde l'échelle de GTK. La variable d'environnement
// EXCELLIUM_FRACTIONAL_SCALE=0 le désactive.

// Prépare le module. À appeler avant de créer la vue Flutter.
void fractional_scale_init(GdkDisplay* display);

// Ouvre le canal par lequel l'application reçoit l'échelle de l'écran.
void fractional_scale_attach(FlView* view);

#endif  // RUNNER_FRACTIONAL_SCALE_H_
