import 'package:excellium_collaboration/excellium_collaboration.dart'
    show CollaborationStatus;
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../assistant/api_key_dialog.dart';
import '../assistant/assistant_chat.dart';
import '../clipboard/cell_clipboard.dart';
import '../collaboration/collaboration.dart';
import '../collaboration/collaboration_dialogs.dart';
import '../columns/delete_column.dart';
import '../files/drive_file_actions.dart';
import '../files/google_drive.dart';
import '../files/workbook_file_actions.dart';
import '../grid/cell_range.dart';
import '../grid/grid_providers.dart';
import '../grid/sheet_grid.dart' show deleteRows;
import '../schema/schema_providers.dart';
import '../styling/style_settings.dart';
import '../views/view_providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/recent_documents_panel.dart';
import '../workbooks/workbook_actions.dart';
import 'sheet_actions.dart';
import 'workbook_providers.dart';

/// Gathers the actions already offered elsewhere (bars, column menus, tabs) and
/// their keyboard shortcuts.
class WorkbookMenuBar extends StatelessWidget {
  const WorkbookMenuBar({super.key});

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        _Menu(label: 'Fichier', entries: _file),
        _Menu(label: 'Édition', entries: _edit),
        _Menu(label: 'Affichage', entries: _display),
        _Menu(label: 'Insertion', entries: _insert),
        _Menu(label: 'Format', entries: _format),
        _Menu(label: 'Données', entries: _data),
        _Menu(label: 'Assistant', entries: _assistant),
      ],
    );
  }
}

/// [watch] follows the state to keep the items up to date; [act] and [screen]
/// stay valid after the menu closes, for the actions that wait (a confirmation,
/// a creation).
typedef _MenuBuilder = List<Widget> Function(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
);

class _Menu extends ConsumerWidget {
  const _Menu({required this.label, required this.entries});

  final String label;
  final _MenuBuilder entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Popover(
      width: 280,
      anchorBuilder: (context, toggle, isOpen) => Semantics(
        button: true,
        child: Material(
          color: isOpen ? AppColors.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: AppInkWell(
            onTap: toggle,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: AppSizes.control,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSubtle,
                ),
              ),
            ),
          ),
        ),
      ),
      // The panel is rebuilt on every opening: the items follow the selection
      // and the state of the workbook.
      panelBuilder: (panelContext, close) => Consumer(
        builder: (_, watch, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: entries(context, watch, ref, close),
        ),
      ),
    );
  }
}

Widget _item({
  required String label,
  required VoidCallback? onTap,
  required VoidCallback close,
  AppIconData? icon,
  String? shortcut,
  bool checked = false,
  bool danger = false,
}) => PanelItem(
  label: label,
  icon: icon,
  danger: danger,
  selected: checked,
  onTap: onTap == null
      ? null
      : () {
          close();
          onTap();
        },
  trailing: shortcut == null
      ? null
      : Text(
          shortcut,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
);

/// Opens the recent documents beside the menu, as the submenus of the column
/// menu.
Widget _recentDocumentsItem(
  BuildContext screen,
  WidgetRef act,
  VoidCallback close,
) => Popover(
  width: recentDocumentsPanelWidth,
  opensBesideEnclosingPanel: true,
  anchorBuilder: (context, toggle, isOpen) => PanelItem(
    key: const Key('recent-documents-item'),
    label: 'Ouvrir les documents récents',
    trailing: AppIcon(
      AppIcons.chevronRight,
      size: 10,
      color: isOpen ? AppColors.accent : AppColors.textMuted,
    ),
    onTap: toggle,
  ),
  panelBuilder: (context, _) => RecentDocumentsPanel(
    onOpen: (workbook) {
      // Before closing the menu, still during the click: a browser only opens
      // a tab then.
      showInNewWindow(screen, act, workbook);
      close();
    },
    // The confirmation would close the menu anyway: a click in it lands
    // outside.
    onDelete: (workbook) {
      close();
      deleteWorkbook(screen, act, workbook);
    },
  ),
);

const _divider = Padding(
  padding: EdgeInsets.symmetric(vertical: 4),
  child: PanelDivider(),
);

List<Widget> _file(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final driveIsOffered = act.read(googleDriveProvider).isConfigured;
  final isSavedOnDrive = watch.watch(workbookDriveFileProvider) != null;
  final driveAccount = watch.watch(driveAccountProvider).value;
  final autoSaveIsOffered = !kIsWeb || driveIsOffered;
  final collaboration = watch.watch(collaborationProvider);
  return [
    _item(
      label: 'Nouveau classeur',
      close: close,
      onTap: () => openNewWorkbook(screen, act),
    ),
    _recentDocumentsItem(screen, act, close),
    _item(
      label: 'Ouvrir un fichier…',
      close: close,
      onTap: () => openWorkbookFile(screen, act),
    ),
    // A browser only rewrites a file of Google Drive.
    if (!kIsWeb || isSavedOnDrive)
      _item(
        label: 'Enregistrer',
        shortcut: 'Ctrl+S',
        close: close,
        onTap: () => saveWorkbook(screen, act),
      ),
    _item(
      // A browser has no "Save" dialog: it downloads.
      label: kIsWeb ? 'Télécharger le classeur' : 'Enregistrer une copie…',
      close: close,
      onTap: () => saveWorkbookCopy(screen, act),
    ),
    _item(
      label: 'Renommer le classeur',
      close: close,
      onTap: () => act.read(renamingWorkbookProvider.notifier).start(),
    ),
    if (act.read(collaborationProvider.notifier).isOffered) ...[
      _divider,
      if (collaboration == null ||
          collaboration.status == CollaborationStatus.ended)
        _item(
          label: 'Partager le classeur…',
          icon: AppIcons.people,
          close: close,
          onTap: () => shareWorkbook(screen, act),
        )
      else
        _item(
          label: collaboration.isHost
              ? 'Arrêter le partage'
              : 'Quitter le partage',
          icon: AppIcons.people,
          close: close,
          onTap: () => act.read(collaborationProvider.notifier).leave(),
        ),
      _item(
        label: 'Rejoindre un classeur partagé…',
        close: close,
        onTap: () => joinSharedWorkbook(screen, act),
      ),
    ],
    if (driveIsOffered) ...[
      _divider,
      _item(
        label: 'Ouvrir depuis Google Drive…',
        close: close,
        onTap: () => openWorkbookFromDrive(screen, act),
      ),
      _item(
        label: 'Enregistrer sur Google Drive…',
        close: close,
        onTap: () => saveWorkbookToDrive(screen, act),
      ),
      if (driveAccount != null)
        _item(
          label: 'Se déconnecter de Google Drive',
          close: close,
          onTap: () => disconnectFromDrive(screen, act),
        ),
    ],
    if (autoSaveIsOffered) ...[
      _divider,
      _item(
        label: 'Sauvegarde automatique',
        checked: watch.watch(workbookAutoSaveProvider),
        close: close,
        onTap: () => toggleAutoSave(screen, act),
      ),
    ],
  ];
}

List<Widget> _edit(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final service = act.read(workbookServiceProvider);
  final undo =
      watch.watch(undoStateProvider).value ?? (canUndo: false, canRedo: false);
  final cell = watch.watch(selectedCellProvider);
  final range = watch.watch(selectedCellRangeProvider);
  final row = watch.watch(selectedRowProvider);
  final column = watch.watch(selectedColumnProvider);
  final selectedRows = watch.watch(selectedWholeRowsProvider);
  final selectedColumns = watch.watch(selectedWholeColumnsProvider);
  final rowsToDelete = selectedRows.length > 1 ? selectedRows : [?row];
  final columnsToDelete = selectedColumns.length > 1
      ? selectedColumns
      : [?column];
  final sheetId = columnsToDelete.firstOrNull?.sheetId;
  final columnCount = sheetId == null
      ? 0
      : watch.watch(columnsProvider(sheetId)).value?.length ?? 0;
  final clipboard = act.read(cellClipboardProvider.notifier);
  final hasSelectedCells = clipboard.hasSelectedCells;
  return [
    _item(
      label: 'Annuler',
      icon: AppIcons.undo,
      shortcut: 'Ctrl+Z',
      close: close,
      onTap: undo.canUndo ? service.undo : null,
    ),
    _item(
      label: 'Rétablir',
      icon: AppIcons.redo,
      shortcut: 'Ctrl+Y',
      close: close,
      onTap: undo.canRedo ? service.redo : null,
    ),
    _divider,
    _item(
      label: 'Couper',
      icon: AppIcons.cut,
      shortcut: 'Ctrl+X',
      close: close,
      onTap: hasSelectedCells ? clipboard.cutToSystemClipboard : null,
    ),
    _item(
      label: 'Copier',
      icon: AppIcons.copy,
      shortcut: 'Ctrl+C',
      close: close,
      onTap: hasSelectedCells ? clipboard.copyToSystemClipboard : null,
    ),
    _item(
      label: 'Coller',
      icon: AppIcons.paste,
      shortcut: 'Ctrl+V',
      close: close,
      onTap: hasSelectedCells ? clipboard.pasteFromSystemClipboard : null,
    ),
    _divider,
    if (range != null)
      _item(
        label: 'Vider les ${range.rows.length * range.columns.length} cellules',
        icon: AppIcons.close,
        shortcut: 'Suppr',
        close: close,
        onTap: () => act
            .read(pendingSavesProvider.notifier)
            .clearCells(range.rows, range.columns),
      )
    else
      _item(
        label: 'Vider la cellule',
        icon: AppIcons.close,
        close: close,
        onTap: cell == null || cell.column.type == ColumnType.formula
            ? null
            : () => act.read(pendingSavesProvider.notifier).save(cell.row, {
                cell.column: null,
              }),
      ),
    _item(
      label: switch (rowsToDelete) {
        [] => 'Supprimer la ligne',
        [final row] => 'Supprimer la ligne ${row.position + 1}',
        _ => 'Supprimer les ${rowsToDelete.length} lignes',
      },
      icon: AppIcons.delete,
      danger: true,
      close: close,
      onTap: rowsToDelete.isEmpty
          ? null
          : () => deleteRows(screen, rowsToDelete),
    ),
    _item(
      label: switch (columnsToDelete) {
        [] => 'Supprimer la colonne',
        [final column] => 'Supprimer la colonne ${column.label}',
        _ => 'Supprimer les ${columnsToDelete.length} colonnes',
      },
      icon: AppIcons.delete,
      danger: true,
      close: close,
      // A sheet always keeps at least one column.
      onTap: columnsToDelete.isEmpty || columnsToDelete.length >= columnCount
          ? null
          : () => deleteColumns(screen, columnsToDelete),
    ),
  ];
}

List<Widget> _display(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final sheet = watch.watch(activeSheetProvider);
  final zoom = act.read(zoomProvider.notifier);
  final pane = watch.watch(calcPaneProvider);
  final kind = sheet == null
      ? LayoutKind.grid
      : watch.watch(viewSpecProvider(sheet.id)).layout.kind;
  final schemaIsShown = watch.watch(schemaDiagramOpenProvider);
  final schema = act.read(schemaDiagramOpenProvider.notifier);
  // The zoom commands apply to what is on screen: the diagram, or the sheet.
  void zoomSchema(SchemaZoomCommand command) =>
      act.read(schemaZoomRequestProvider.notifier).request(command);
  void layout(LayoutKind next) {
    if (sheet == null) return;
    act.read(viewSpecProvider(sheet.id).notifier).setLayout(ViewLayout(next));
    // A layout is that of a sheet: choosing one leads back to it.
    schema.close();
  }

  return [
    _item(
      label: 'Grille',
      icon: AppIcons.grid,
      checked: kind == LayoutKind.grid && !schemaIsShown,
      close: close,
      onTap: () => layout(LayoutKind.grid),
    ),
    _item(
      label: 'Kanban',
      icon: AppIcons.kanban,
      checked: kind == LayoutKind.kanban && !schemaIsShown,
      close: close,
      onTap: () => layout(LayoutKind.kanban),
    ),
    _item(
      label: 'Calendrier',
      icon: AppIcons.calendar,
      checked: kind == LayoutKind.calendar && !schemaIsShown,
      close: close,
      onTap: () => layout(LayoutKind.calendar),
    ),
    _item(
      label: 'Chronologie',
      icon: AppIcons.timeline,
      checked: kind == LayoutKind.timeline && !schemaIsShown,
      close: close,
      onTap: () => layout(LayoutKind.timeline),
    ),
    _divider,
    _item(
      label: 'Schéma du classeur',
      icon: AppIcons.schema,
      checked: schemaIsShown,
      close: close,
      onTap: schema.toggle,
    ),
    _divider,
    _item(
      label: 'Zoom avant',
      shortcut: 'Ctrl++',
      close: close,
      onTap: schemaIsShown
          ? () => zoomSchema(SchemaZoomCommand.zoomIn)
          : zoom.zoomIn,
    ),
    _item(
      label: 'Zoom arrière',
      shortcut: 'Ctrl+-',
      close: close,
      onTap: schemaIsShown
          ? () => zoomSchema(SchemaZoomCommand.zoomOut)
          : zoom.zoomOut,
    ),
    _item(
      label: 'Taille réelle',
      shortcut: 'Ctrl+0',
      close: close,
      onTap: schemaIsShown
          ? () => zoomSchema(SchemaZoomCommand.actualSize)
          : zoom.reset,
    ),
    _divider,
    _item(
      label: 'Cases de calcul',
      checked: !pane.hidden,
      close: close,
      onTap: act.read(calcPaneProvider.notifier).toggle,
    ),
  ];
}

List<Widget> _insert(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final sheet = watch.watch(activeSheetProvider);
  final service = act.read(workbookServiceProvider);
  return [
    _item(
      label: 'Ligne',
      icon: AppIcons.plus,
      close: close,
      onTap: sheet == null ? null : () => service.addRow(sheet.id),
    ),
    _item(
      label: 'Colonne',
      icon: AppIcons.plus,
      close: close,
      onTap: sheet == null ? null : () => service.addColumn(sheet.id),
    ),
    _item(
      label: 'Feuille',
      icon: AppIcons.plus,
      close: close,
      onTap: () => addSheet(act),
    ),
  ];
}

List<Widget> _format(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final column = watch.watch(selectedColumnProvider);
  final cell = watch.watch(selectedCellProvider);
  final selection = watch.watch(selectionProvider);
  final target = column != null && !(selection is CellSelected && cell == null);
  // The same settings as the style bar.
  final settings = column == null
      ? null
      : StyleSettings.watch(watch, column, cell?.row);
  final style = settings?.style;
  final service = act.read(workbookServiceProvider);
  VoidCallback? apply(CellStyle patch) {
    if (!target) return null;
    return () {
      final row = cell?.row;
      if (row == null) {
        service.styleColumn(column, patch);
      } else {
        service.styleCell(row, column, patch);
      }
    };
  }

  final text = settings?.choosesTextStyle ?? false;
  return [
    _item(
      label: 'Gras',
      checked: style?.bold ?? false,
      close: close,
      onTap: text ? apply(CellStyle(bold: !(style?.bold ?? false))) : null,
    ),
    _item(
      label: 'Italique',
      checked: style?.italic ?? false,
      close: close,
      onTap: text ? apply(CellStyle(italic: !(style?.italic ?? false))) : null,
    ),
    _item(
      label: 'Souligné',
      checked: style?.underline ?? false,
      close: close,
      onTap: text
          ? apply(CellStyle(underline: !(style?.underline ?? false)))
          : null,
    ),
    _divider,
    for (final (align, label, icon) in const [
      (TextAlignment.left, 'Aligner à gauche', AppIcons.alignLeft),
      (TextAlignment.center, 'Centrer', AppIcons.alignCenter),
      (TextAlignment.right, 'Aligner à droite', AppIcons.alignRight),
    ])
      _item(
        label: label,
        icon: icon,
        checked: style?.align == align,
        close: close,
        onTap: apply(CellStyle(align: align)),
      ),
  ];
}

List<Widget> _data(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final sheet = watch.watch(activeSheetProvider);
  final column = watch.watch(selectedColumnProvider);
  if (sheet == null) return const [];
  final spec = watch.watch(viewSpecProvider(sheet.id));
  final view = act.read(viewSpecProvider(sheet.id).notifier);
  final sort = spec.query.sort;
  final grouped = column != null && spec.groupBy == column.id;
  return [
    _item(
      label: 'Trier par ordre croissant',
      icon: AppIcons.sortAscending,
      checked: column != null && sort?.columnId == column.id && sort!.ascending,
      close: close,
      onTap: column == null
          ? null
          : () => view.toggleSort(column.id, ascending: true),
    ),
    _item(
      label: 'Trier par ordre décroissant',
      icon: AppIcons.sortDescending,
      checked:
          column != null && sort?.columnId == column.id && !sort!.ascending,
      close: close,
      onTap: column == null
          ? null
          : () => view.toggleSort(column.id, ascending: false),
    ),
    _item(
      label: grouped ? 'Ne plus regrouper' : 'Regrouper par cette colonne',
      icon: AppIcons.group,
      close: close,
      onTap: column == null || !canGroupBy(column.type)
          ? null
          : () => view.setGroupBy(grouped ? null : column.id),
    ),
    _divider,
    _item(
      label: 'Effacer les tris, filtres et regroupement',
      close: close,
      onTap: spec.query.isEmpty && spec.groupBy == null
          ? null
          : view.clearCriteria,
    ),
  ];
}

List<Widget> _assistant(
  BuildContext screen,
  WidgetRef watch,
  WidgetRef act,
  VoidCallback close,
) {
  final isOpen = watch.watch(assistantPanelOpenProvider);
  final chat = watch.watch(assistantChatProvider);
  return [
    _item(
      label: 'Afficher l\'assistant',
      icon: AppIcons.assistant,
      checked: isOpen,
      close: close,
      onTap: act.read(assistantPanelOpenProvider.notifier).toggle,
    ),
    _item(
      label: 'Nouvelle conversation',
      icon: AppIcons.plus,
      close: close,
      onTap: chat.entries.isEmpty
          ? null
          : act.read(assistantChatProvider.notifier).startNewConversation,
    ),
    _divider,
    _item(
      label: 'Clé API Anthropic…',
      close: close,
      onTap: () => showApiKeyDialog(screen),
    ),
  ];
}
