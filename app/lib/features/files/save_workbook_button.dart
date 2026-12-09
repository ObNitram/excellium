import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../workbooks/current_workbook.dart';
import 'workbook_file_actions.dart';

/// On a computer only: a browser cannot write a file of the disk.
class SaveWorkbookButton extends ConsumerWidget {
  const SaveWorkbookButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fileLocation = ref.watch(workbookFileLocationProvider);
    return IconBtn(
      key: const Key('save-workbook'),
      tooltip: fileLocation == null
          ? 'Enregistrer… (Ctrl+S)'
          : 'Enregistrer (Ctrl+S)\n$fileLocation',
      icon: AppIcons.save,
      onPressed: () => saveWorkbook(context, ref),
    );
  }
}
