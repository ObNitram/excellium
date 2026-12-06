import 'package:excellium_core/excellium_core.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Shown when the storage could not be opened at startup.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Excellium',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Le classeur n\'a pas pu être ouvert',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    error is StoreFromNewerVersionException
                        ? 'Il a été ouvert par une version plus récente '
                              'd\'Excellium, dont celle-ci ne connaît pas tout '
                              'le contenu. Vos données n\'ont pas été '
                              'modifiées. Ouvrez-le avec la version la plus '
                              'récente d\'Excellium.'
                        : 'Excellium n\'a pas réussi à ouvrir sa base de '
                              'données sur cet appareil. Vos données n\'ont pas '
                              'été modifiées. Fermez l\'application puis '
                              'relancez-la.',
                    style: const TextStyle(fontSize: 13, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    'Détail technique : $error',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
