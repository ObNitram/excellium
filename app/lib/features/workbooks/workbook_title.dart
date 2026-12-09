import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/confirm.dart';
import '../../shared/name_field.dart';
import 'current_workbook.dart';

/// "Budget — Excellium", in the task bar or on the tab: tells the windows
/// apart.
String windowTitleFor(String workbookName) => '$workbookName — Excellium';

/// The name of the workbook in the title bar; a click renames it in place.
class WorkbookTitle extends ConsumerWidget {
  const WorkbookTitle({super.key});

  static const _style = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: AppColors.text,
  );

  static const double _widestName = 280;

  /// [context] is the title bar, which stays once the field closes.
  static Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    try {
      await ref.read(workbookNameProvider.notifier).rename(name);
    } on Object catch (error) {
      if (!context.mounted) return;
      await showMessage(
        context,
        title: 'Le classeur n\'a pas pu être renommé',
        message: 'Détail technique : $error',
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // In a narrow window, the menus need the room more than a long name.
    final maxWidth = math.min(
      _widestName,
      MediaQuery.sizeOf(context).width / 4,
    );
    final name = ref.watch(workbookNameProvider);
    final renaming = ref.read(renamingWorkbookProvider.notifier);
    if (ref.watch(renamingWorkbookProvider)) {
      return NameBox(
        name: name,
        semanticLabel: 'Nom du classeur',
        style: _style,
        height: AppSizes.control,
        maxWidth: maxWidth,
        // An empty name is rejected: the workbook keeps its own.
        onSave: (name) => _rename(context, ref, name),
        onDone: renaming.stop,
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Tooltip(
        message: 'Renommer le classeur',
        child: AppInkWell(
          onTap: renaming.start,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: AppSizes.control,
            padding: const EdgeInsets.symmetric(horizontal: NameField.margin),
            // As wide as the name, not as the room it is given.
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _style,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
