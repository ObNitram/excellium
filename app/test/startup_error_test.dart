import 'package:excellium_app/app/startup_error_app.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('explique l\'échec d\'ouverture et montre le détail', (
    tester,
  ) async {
    await tester.pumpWidget(
      const StartupErrorApp(error: 'dossier de données introuvable'),
    );

    expect(find.text('Le classeur n\'a pas pu être ouvert'), findsOneWidget);
    expect(
      find.textContaining('dossier de données introuvable'),
      findsOneWidget,
    );
  });

  testWidgets('dit qu\'une version plus récente a ouvert le classeur, plutôt '
      'que de faire relancer l\'application', (tester) async {
    await tester.pumpWidget(
      const StartupErrorApp(
        error: StoreFromNewerVersionException(
          storedVersion: 9,
          supportedVersion: 8,
        ),
      ),
    );

    expect(
      find.textContaining('ouvert par une version plus récente'),
      findsOneWidget,
    );
    expect(find.textContaining('relancez-la'), findsNothing);
  });
}
