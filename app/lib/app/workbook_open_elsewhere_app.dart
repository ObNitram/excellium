import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../features/workbooks/workbook_title.dart';
import 'theme.dart';

/// Shown while the workbook is open in another tab or window; the application
/// starts by itself once it is closed there.
class WorkbookOpenElsewhereApp extends StatelessWidget {
  const WorkbookOpenElsewhereApp({
    super.key,
    required this.workbookName,
    this.inBrowser = kIsWeb,
  });

  final String workbookName;
  final bool inBrowser;

  @override
  Widget build(BuildContext context) {
    final elsewhere = inBrowser ? 'un autre onglet' : 'une autre fenêtre';
    final closeIt = inBrowser
        ? 'Fermez l\'autre onglet : celui-ci ouvrira alors le classeur de '
              'lui-même.'
        : 'Fermez l\'autre fenêtre : celle-ci ouvrira alors le classeur '
              'd\'elle-même.';
    return MaterialApp(
      title: windowTitleFor(workbookName),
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
                  Text(
                    '« $workbookName » est déjà ouvert dans $elsewhere',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Un classeur ne s\'ouvre qu\'à un endroit à la fois : '
                    'Ctrl+Z dans l\'un déferait ce qui a été fait dans '
                    'l\'autre. $closeIt',
                    style: const TextStyle(fontSize: 13, height: 1.5),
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
