import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;

/// Reconnaît le second de deux clics rapprochés, sans retarder le premier.
///
/// Le détecteur de gestes de Flutter attend la fin du délai de double-clic
/// avant de signaler un clic simple. Ici l'appelant traite chaque clic tout
/// de suite, et demande à [tap] si ce clic complète un double-clic.
///
/// Le délai est tenu par un minuteur et non par l'heure de l'ordinateur : il
/// ne dépend ni d'un changement d'heure ni, dans les tests, du temps que la
/// machine met à dessiner entre les deux clics.
class DoubleTap {
  Timer? _window;

  /// Signale un clic. Renvoie `true` s'il suit le précédent d'assez près ;
  /// le clic suivant en commence alors un nouveau.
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

  /// À appeler quand le composant disparaît.
  void dispose() => _window?.cancel();
}
