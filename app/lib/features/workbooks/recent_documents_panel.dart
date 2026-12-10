import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/dates.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import 'current_workbook.dart';
import 'workbook_catalog.dart';
import 'workbook_storage.dart';
import 'workbook_windows.dart';

const double recentDocumentsPanelWidth = 420;

/// Beside File → Ouvrir les documents récents: the workbooks of the
/// application, the most recently opened first, each with the file it was
/// opened from or last saved to. Each one opens in a new tab or window, except
/// the workbook of this window and those open elsewhere.
///
/// Read again on every opening of the panel.
class RecentDocumentsPanel extends ConsumerStatefulWidget {
  const RecentDocumentsPanel({
    super.key,
    required this.onOpen,
    required this.onDelete,
  });

  /// Called during the click: a browser only opens a tab then.
  final void Function(WorkbookEntry workbook) onOpen;

  final void Function(WorkbookEntry workbook) onDelete;

  @override
  ConsumerState<RecentDocumentsPanel> createState() =>
      _RecentDocumentsPanelState();
}

typedef _Listing = ({List<WorkbookEntry> workbooks, Set<String> openElsewhere});

class _RecentDocumentsPanelState extends ConsumerState<RecentDocumentsPanel> {
  late final Future<_Listing> _listing = _read();

  Future<_Listing> _read() async {
    final current = ref.read(openedWorkbookProvider).id;
    final workbooks = byMostRecentlyOpened(
      await ref.read(workbookCatalogProvider).read(),
    );
    final openElsewhere = await ref.read(workbookStorageProvider).openElsewhere(
      [
        for (final workbook in workbooks)
          if (workbook.id != current) workbook.id,
      ],
    );
    return (workbooks: workbooks, openElsewhere: openElsewhere);
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(openedWorkbookProvider).id;
    final currentName = ref.watch(workbookNameProvider);
    final opensTabs = ref.watch(workbookWindowsProvider).opensTabs;
    final now = ref.read(clockProvider)();
    return FutureBuilder(
      future: _listing,
      builder: (context, snapshot) {
        if (snapshot.error case final error?) {
          return PanelNote(
            'La liste des documents récents n\'a pas pu être lue. '
            'Détail technique : $error',
          );
        }
        final listing = snapshot.data;
        if (listing == null) {
          return const SizedBox(
            height: 64,
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final workbook in listing.workbooks)
              if (workbook.id == current)
                _WorkbookRow(
                  name: currentName,
                  fileLocation: shownFileLocation(workbook),
                  detail: opensTabs ? 'Dans cet onglet' : 'Dans cette fenêtre',
                  isCurrent: true,
                )
              else if (listing.openElsewhere.contains(workbook.id))
                _WorkbookRow(
                  name: workbook.name,
                  fileLocation: shownFileLocation(workbook),
                  detail: opensTabs
                      ? 'Ouvert dans un autre onglet'
                      : 'Ouvert dans une autre fenêtre',
                )
              else
                _WorkbookRow(
                  name: workbook.name,
                  fileLocation: shownFileLocation(workbook),
                  detail: recentDateLabel(workbook.lastOpenedAt, now: now),
                  onOpen: () => widget.onOpen(workbook),
                  onDelete: () => widget.onDelete(workbook),
                ),
          ],
        );
      },
    );
  }
}

/// The full path of its file on a computer, its name in a browser, or
/// "Google Drive : Budget.excellium".
String? shownFileLocation(WorkbookEntry workbook) =>
    switch (workbook.driveFile) {
      final driveFile? => 'Google Drive : ${driveFile.name}',
      null => workbook.fileLocation,
    };

/// Without [onOpen], the workbook cannot be opened from here: it is the one of
/// this window, or it is open elsewhere.
class _WorkbookRow extends StatelessWidget {
  const _WorkbookRow({
    required this.name,
    required this.fileLocation,
    required this.detail,
    this.isCurrent = false,
    this.onOpen,
    this.onDelete,
  });

  final String name;

  /// Whole, even if it takes several lines.
  final String? fileLocation;

  /// Where it is open, or when it was last opened.
  final String detail;
  final bool isCurrent;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final texts = Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: isCurrent
                  ? AppColors.accent
                  : onOpen == null
                  ? AppColors.textMuted
                  : AppColors.text,
              fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          if (fileLocation case final fileLocation?) ...[
            const SizedBox(height: 2),
            Text(
              fileLocation,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );
    return Material(
      color: isCurrent ? AppColors.accentTint : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: Row(
        children: [
          Expanded(
            child: onOpen == null
                ? texts
                : Semantics(
                    button: true,
                    child: AppInkWell(
                      onTap: onOpen,
                      borderRadius: BorderRadius.circular(6),
                      child: texts,
                    ),
                  ),
          ),
          if (onDelete != null) ...[
            IconBtn(
              tooltip: 'Supprimer le classeur',
              icon: AppIcons.delete,
              size: AppSizes.smallControl,
              iconSize: 14,
              color: AppColors.textMuted,
              onPressed: onDelete,
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }
}
