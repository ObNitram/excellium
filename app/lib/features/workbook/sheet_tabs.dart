import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/double_tap.dart';
import '../../shared/drag_data.dart';
import '../../shared/name_field.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../schema/schema_providers.dart';
import 'sheet_actions.dart';
import 'workbook_providers.dart';

/// The add button is to the right of the tabs. A tab is moved by dragging it
/// onto another, renamed in place with a double-click, and deleted from its
/// menu.
class SheetTabs extends ConsumerWidget {
  const SheetTabs({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheets = ref.watch(sheetsProvider).value ?? const [];
    final active = ref.watch(activeSheetProvider);
    // While the diagram of the workbook is shown, no sheet is on screen: no
    // tab is the active one, and each of them offers its menu, to rename or
    // delete a table without leaving the diagram.
    final schemaIsShown = ref.watch(schemaDiagramOpenProvider);
    final service = ref.read(workbookServiceProvider);

    void move(SheetId movedId, SheetId targetId) {
      final from = sheets.indexWhere((s) => s.id == movedId);
      final target = sheets.indexWhere((s) => s.id == targetId);
      if (from < 0 || target < 0 || from == target) return;
      // The dropped tab takes the place of the one it is dropped on.
      service.moveSheet(from, target);
    }

    return LinedBox(
      height: AppSizes.tabsHeight,
      color: AppColors.header,
      // The top line is drawn on top, like the inner shadow of the mockup: the
      // tabs keep the whole height.
      edges: const [Edges(top: Line(AppColors.headerLine))],
      padding: const EdgeInsets.only(left: 6, right: 12),
      child: Row(
        children: [
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final sheet in sheets)
                    DragTarget<SheetDrag>(
                      key: ValueKey(sheet.id),
                      onWillAcceptWithDetails: (d) => d.data.id != sheet.id,
                      onAcceptWithDetails: (d) => move(d.data.id, sheet.id),
                      builder: (context, candidates, _) => _SheetTab(
                        sheet: sheet,
                        selected: sheet.id == active?.id && !schemaIsShown,
                        offersItsMenu: schemaIsShown || sheet.id == active?.id,
                        dropping: candidates.isNotEmpty,
                        // A workbook always has at least one sheet.
                        deletable: sheets.length > 1,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconBtn(
            tooltip: 'Ajouter une feuille',
            icon: AppIcons.plus,
            size: 36,
            onPressed: () => addSheet(ref),
          ),
        ],
      ),
    );
  }
}

/// A click displays the sheet, a double-click renames it, and the arrow of the
/// tab opens its menu (rename, delete).
class _SheetTab extends ConsumerStatefulWidget {
  const _SheetTab({
    required this.sheet,
    required this.selected,
    required this.offersItsMenu,
    required this.dropping,
    required this.deletable,
  });

  final Sheet sheet;
  final bool selected;

  /// The active tab does, and every tab while the diagram is shown.
  final bool offersItsMenu;

  /// Whether another tab is being dropped onto this one.
  final bool dropping;
  final bool deletable;

  @override
  ConsumerState<_SheetTab> createState() => _SheetTabState();
}

class _SheetTabState extends ConsumerState<_SheetTab> {
  final _doubleTap = DoubleTap();

  @override
  void dispose() {
    _doubleTap.dispose();
    super.dispose();
  }

  /// The double-click is detected here, as for column headers, so as not to
  /// delay the single click.
  void _onTap() {
    ref.read(chosenSheetIdProvider.notifier).choose(widget.sheet.id);
    ref.read(schemaDiagramOpenProvider.notifier).close();
    if (_doubleTap.tap()) _rename();
  }

  void _rename() =>
      ref.read(renamingSheetProvider.notifier).start(widget.sheet.id);

  @override
  Widget build(BuildContext context) {
    final sheet = widget.sheet;
    final selected = widget.selected;
    final renaming = ref.watch(renamingSheetProvider) == sheet.id;
    final color = selected ? AppColors.accent : AppColors.textSubtle;

    Widget label({required bool floating}) => Container(
      height: AppSizes.tabsHeight,
      alignment: Alignment.center,
      // The arrow of the menu takes the place of the right margin.
      padding: EdgeInsets.only(
        left: 18,
        right: widget.offersItsMenu && !floating ? 0 : 18,
      ),
      child: Text(
        sheet.name,
        style: TextStyle(
          fontSize: 13,
          fontWeight: selected || floating ? FontWeight.w600 : FontWeight.w500,
          color: floating ? AppColors.accent : color,
        ),
      ),
    );

    // The active tab is white, with a 2 px underline and a border on the left
    // and on the right; these lines are drawn on top, without shifting the
    // text.
    return LinedBox(
      height: AppSizes.tabsHeight,
      color: selected ? AppColors.surface : null,
      edges: [
        if (selected)
          const Edges(
            left: Line(AppColors.headerLine),
            right: Line(AppColors.headerLine),
            bottom: Line(AppColors.accent, 2),
          ),
        if (widget.dropping) const Edges(left: Line(AppColors.accent, 3)),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (renaming)
            _NameEditor(sheet: sheet)
          else
            Draggable<SheetDrag>(
              data: SheetDrag(sheet.id),
              axis: Axis.horizontal,
              feedback: Material(
                elevation: 4,
                color: AppColors.surface,
                child: label(floating: true),
              ),
              childWhenDragging: Opacity(
                opacity: 0.4,
                child: label(floating: false),
              ),
              child: Semantics(
                button: true,
                selected: selected,
                child: AppInkWell(onTap: _onTap, child: label(floating: false)),
              ),
            ),
          if (widget.offersItsMenu)
            Popover(
              width: 220,
              above: true,
              anchorBuilder: (context, toggle, isOpen) => Tooltip(
                message: 'Options de la feuille ${sheet.name}',
                // Without this Material, the hover would be painted under the
                // background of the tab.
                child: Material(
                  type: MaterialType.transparency,
                  child: _ArrowInkWell(
                    onTap: toggle,
                    child: Container(
                      width: 32,
                      height: AppSizes.tabsHeight,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(left: 8),
                      child: AppIcon(
                        AppIcons.chevronDown,
                        size: 10,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ),
              panelBuilder: (context, close) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  PanelItem(
                    icon: AppIcons.rename,
                    label: 'Renommer',
                    onTap: () {
                      close();
                      _rename();
                    },
                  ),
                  PanelItem(
                    icon: AppIcons.delete,
                    label: 'Supprimer la feuille',
                    danger: true,
                    onTap: widget.deletable
                        ? () {
                            close();
                            deleteSheet(this.context, ref, sheet);
                          }
                        : null,
                  ),
                  if (!widget.deletable)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(10, 2, 10, 8),
                      child: Text(
                        'Un classeur garde toujours au moins une feuille.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Takes the place of the name in the tab. It widens with the text, which does
/// not move when it turns into an input field.
class _NameEditor extends ConsumerWidget {
  const _NameEditor({required this.sheet});

  final Sheet sheet;

  static const double _nameLeftMargin = 18;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.text,
    );
    final renaming = ref.read(renamingSheetProvider.notifier);
    return Padding(
      padding: const EdgeInsets.only(left: _nameLeftMargin - NameField.margin),
      child: NameBox(
        name: sheet.name,
        semanticLabel: 'Nom de la feuille',
        style: style,
        // An empty name is rejected: the sheet keeps its own.
        onSave: (name) =>
            ref.read(workbookServiceProvider).renameSheet(sheet, name),
        onDone: () => renaming.stop(sheet.id),
      ),
    );
  }
}

/// The whole height of the tab can be clicked, but the hover background is a
/// rounded square around the arrow, like that of the buttons, which leaves the
/// lines of the tab visible.
class _ArrowInkWell extends AppInkWell {
  const _ArrowInkWell({super.onTap, super.child})
    : super(borderRadius: const BorderRadius.all(Radius.circular(6)));

  /// Middle of the 10 px arrow, placed 8 px from the left edge.
  static const double _arrowCenter = 13;

  @override
  RectCallback getRectCallback(RenderBox referenceBox) =>
      () => Rect.fromCenter(
        center: Offset(_arrowCenter, referenceBox.size.height / 2),
        width: 20,
        height: 20,
      );
}
