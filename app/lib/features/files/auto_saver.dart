import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/confirm.dart';
import '../../shared/providers.dart';
import '../workbooks/current_workbook.dart';
import 'workbook_file_actions.dart';

/// While File → Sauvegarde automatique is on, writes the workbook to its file
/// once it has not changed for [delay]: a burst of changes makes one write.
/// A failed write is reported once, until a write succeeds again; the next
/// change tries again.
///
/// A change made in the very last moments before the window closes is not
/// written.
class AutoSaver extends ConsumerStatefulWidget {
  const AutoSaver({super.key, required this.child});

  static const delay = Duration(seconds: 2);

  final Widget child;

  @override
  ConsumerState<AutoSaver> createState() => _AutoSaverState();
}

class _AutoSaverState extends ConsumerState<AutoSaver> {
  StreamSubscription<void>? _changes;
  Timer? _pendingSave;
  bool _failureReported = false;

  @override
  void initState() {
    super.initState();
    _changes = ref
        .read(workbookServiceProvider)
        .history
        .changes
        .listen((_) => _saveSoon());
  }

  @override
  void dispose() {
    _pendingSave?.cancel();
    _changes?.cancel();
    super.dispose();
  }

  void _saveSoon() {
    if (!ref.read(workbookAutoSaveProvider)) return;
    _pendingSave?.cancel();
    _pendingSave = Timer(AutoSaver.delay, _save);
  }

  Future<void> _save() async {
    final fileLocation = ref.read(workbookFileLocationProvider);
    if (!ref.read(workbookAutoSaveProvider) || fileLocation == null) return;
    try {
      await writeWorkbookFile(ref, fileLocation);
      _failureReported = false;
    } on Object catch (error) {
      if (_failureReported || !mounted) return;
      _failureReported = true;
      unawaited(
        showMessage(
          context,
          title: 'La sauvegarde automatique a échoué',
          message:
              'Dans « $fileLocation ». Le fichier garde son contenu '
              'précédent ; la prochaine modification sera de nouveau '
              'enregistrée.\n\nDétail technique : $error',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
