import 'package:material_ui/material_ui.dart';

/// Le [InkWell] de l'application : le curseur y est une main tant qu'on peut
/// cliquer, une flèche sinon.
///
/// Sur ordinateur, un [InkWell] ordinaire laisse la flèche, et aucun thème ne
/// permet de le changer. Toute zone cliquable passe donc par celui-ci ; une
/// zone qui n'est pas un bouton (une cellule, un faux champ) y choisit un
/// autre curseur. Le test `architecture_test.dart` vérifie cette règle.
class AppInkWell extends InkWell {
  const AppInkWell({
    super.key,
    super.child,
    super.onTap,
    super.borderRadius,
    super.hoverColor,
    super.mouseCursor = WidgetStateMouseCursor.clickable,
  });
}
