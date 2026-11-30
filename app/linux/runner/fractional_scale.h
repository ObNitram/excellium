#ifndef RUNNER_FRACTIONAL_SCALE_H_
#define RUNNER_FRACTIONAL_SCALE_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Fractional scale of the screen (125 %, 150 %…) on Wayland.
//
// GTK 3 only knows integer scales: on a 150 % screen, it reports 200 % to
// Flutter, and the compositor then shrinks the image, which makes it blurry.
// This module asks the compositor for the actual scale, passes it on to the
// application, and displays pixel for pixel the part of the image that the
// application drew at that scale. The Dart side is in
// lib/bootstrap/fractional_scale.dart.
//
// Without Wayland, without the required protocols, or if Flutter no longer
// presents its images as expected, the module does nothing and the application
// keeps the scale of GTK. The environment variable
// EXCELLIUM_FRACTIONAL_SCALE=0 disables it.

// Must be called before creating the Flutter view.
void fractional_scale_init(GdkDisplay* display);

// Opens the channel through which the application receives the screen scale.
void fractional_scale_attach(FlView* view);

#endif  // RUNNER_FRACTIONAL_SCALE_H_
