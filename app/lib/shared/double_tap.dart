import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;

/// Recognizes the second of two close taps without delaying the first one.
///
/// Flutter's gesture detector waits for the end of the double-tap delay before
/// reporting a single tap. Here the caller handles each tap right away, and
/// asks [tap] whether it completes a double tap.
///
/// The delay is kept by a timer rather than by the clock of the computer: it
/// depends neither on a clock change nor, in tests, on the time the machine
/// takes to draw between the two taps.
class DoubleTap {
  Timer? _window;

  /// Returns `true` if this tap closely follows the previous one; the next tap
  /// then starts a new sequence.
  bool tap() {
    final window = _window;
    _window = null;
    if (window != null && window.isActive) {
      window.cancel();
      return true;
    }
    _window = Timer(kDoubleTapTimeout, () {});
    return false;
  }

  void dispose() => _window?.cancel();
}
