import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

import 'package:flutter/services.dart';

import '../../shared/app_icons.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/workbook_fields.dart';
import '../../shared/providers.dart';

import 'package:excellium_core/excellium_core.dart';

import '../assistant/assistant_chat.dart';
import '../assistant/assistant_panel.dart';
import '../calendar/calendar_view.dart';
import '../clipboard/cell_clipboard.dart';
import '../clipboard/system_clipboard.dart';
import '../collaboration/collaboration.dart';
import '../collaboration/collaboration_button.dart';
import '../files/auto_saver.dart';
import '../files/save_workbook_button.dart';
import '../files/workbook_file_actions.dart';
import '../constraints/constraint_text.dart';
import '../constraints/constraint_violations_button.dart';
import '../timeline/timeline_view.dart';
import '../editing/edit_bar.dart';
import '../grid/grid_providers.dart';
import '../grid/grid_shimmer.dart';
import '../grid/sheet_grid.dart';
import '../kanban/kanban_board.dart';
import '../schema/schema_diagram.dart';
import '../schema/schema_providers.dart';
import '../styling/style_bar.dart';
import '../views/view_bar.dart';
import '../views/view_providers.dart';
import '../workbooks/current_workbook.dart';
import '../workbooks/workbook_title.dart';
import 'menu_bar.dart';
import 'sheet_tabs.dart';
import 'workbook_providers.dart';

class WorkbookScreen extends ConsumerStatefulWidget {
  const WorkbookScreen({super.key});

  @override
  ConsumerState<WorkbookScreen> createState() => _WorkbookScreenState();
}

class _WorkbookScreenState extends ConsumerState<WorkbookScreen> {
  void Function()? _stopAnsweringBrowserClipboard;

  @override
  void initState() {
    super.initState();
    // An empty workbook gets a first sheet.
    Future.microtask(
      () => ref.read(workbookServiceProvider).ensureDefaultSheet(),
    );
    Future.microtask(
      () => ref.read(workbookNameProvider.notifier).recordOpening(),
    );
    if (kIsWeb) {
      CellClipboard clipboard() => ref.read(cellClipboardProvider.notifier);
      _stopAnsweringBrowserClipboard = ref
          .read(systemClipboardProvider)
          .answerBrowser((
            copy: () => _browserClipboardIsForCells ? clipboard().copy() : null,
            cut: () => _browserClipboardIsForCells ? clipboard().cut() : null,
            takesPaste: () => _browserClipboardIsForCells,
            paste: (content) => unawaited(clipboard().paste(content)),
          ));
    }
  }

  @override
  void dispose() {
    _stopAnsweringBrowserClipboard?.call();
    super.dispose();
  }

  /// A dialog over the workbook keeps the copy, cut and paste commands of the
  /// browser, which the keys of the workbook do not reach either.
  bool get _browserClipboardIsForCells =>
      mounted &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      ref.read(cellClipboardProvider.notifier).keysActOnCells;

  void _sayWhatPasteLeftOut(PasteLeftOut? leftOut) {
    if (leftOut == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          content: Text(pasteLeftOutText(leftOut)),
        ),
      );
  }

  void _sayRefusedSharedEdit() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          content: Text(refusedSharedEditText),
        ),
      );
  }

  /// The edit bar explains a refusal of the selected cell; a card dragged in a
  /// kanban, or a row created in a calendar, gets a message at the bottom.
  void _explainRefusal(ConstraintRefusalException? refusal) {
    if (refusal == null) return;
    final cell = ref.read(selectedCellProvider);
    final isSelectedCell =
        cell != null &&
        cell.row.id == refusal.row.id &&
        cell.column.id == refusal.violation.column.id;
    if (isSelectedCell) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 520,
          content: Text(constraintRefusalText(refusal.violation)),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      refusedCellWriteProvider,
      (_, refusal) => _explainRefusal(refusal),
    );
    ref.listen(
      cellClipboardProvider,
      (_, leftOut) => _sayWhatPasteLeftOut(leftOut),
    );
    ref.listen(
      refusedSharedEditCountProvider,
      (_, _) => _sayRefusedSharedEdit(),
    );
    final sheets = ref.watch(sheetsProvider);
    final active = ref.watch(activeSheetProvider);

    final zoom = ref.watch(zoomProvider);
    final assistantIsOpen = ref.watch(assistantPanelOpenProvider);
    final schemaIsShown = ref.watch(schemaDiagramOpenProvider);
    return AutoSaver(
      child: Scaffold(
        // A separate focus scope: when the focused field disappears (a whole
        // column gets selected), the focus comes back here and the shortcuts keep
        // working.
        body: FocusScope(
          autofocus: true,
          onKeyEvent: _onKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The bars are a whole number of pixels, so that the sheet starts
              // on a whole pixel.
              const PixelHeight(child: _TitleBar()),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // The diagram covers the whole workbook: the bars of
                          // the sheet give way to it, and the tabs lead back to
                          // a sheet.
                          if (schemaIsShown)
                            const Expanded(child: SchemaDiagram())
                          else ...[
                            const PixelHeight(child: StyleBar()),
                            const PixelHeight(child: EditBar()),
                            if (active != null)
                              PixelHeight(
                                key: ValueKey(active.id),
                                child: ViewBar(sheet: active),
                              ),
                            Expanded(
                              child: sheets.when(
                                loading: () => const GridShimmer(),
                                error: (error, _) => Center(
                                  child: Text(
                                    'Le classeur n\'a pas pu être chargé : '
                                    '$error',
                                  ),
                                ),
                                data: (_) => active == null
                                    ? const SizedBox.shrink()
                                    : _Zoomed(
                                        zoom: zoom,
                                        child: _SheetBody(
                                          key: ValueKey(active.id),
                                          sheet: active,
                                        ),
                                      ),
                              ),
                            ),
                          ],
                          const PixelHeight(child: SheetTabs()),
                        ],
                      ),
                    ),
                    if (assistantIsOpen) const AssistantPanel(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Ctrl+S saves, on a computer and, in a browser, for a workbook whose file
  /// is on Google Drive; Ctrl+Z and Ctrl+Y (or Ctrl+Shift+Z) undo and
  /// redo; Ctrl+C, Ctrl+X and Ctrl+V copy, cut and paste the selected cells;
  /// Ctrl++, Ctrl+- and Ctrl+0 set the zoom.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed && !keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final zoomCommand = switch (key) {
      LogicalKeyboardKey.equal ||
      LogicalKeyboardKey.add ||
      LogicalKeyboardKey.numpadAdd => SchemaZoomCommand.zoomIn,
      LogicalKeyboardKey.minus ||
      LogicalKeyboardKey.numpadSubtract => SchemaZoomCommand.zoomOut,
      LogicalKeyboardKey.digit0 ||
      LogicalKeyboardKey.numpad0 => SchemaZoomCommand.actualSize,
      _ => null,
    };
    if (zoomCommand != null) {
      // The shortcuts zoom what is on screen: the diagram, or the sheet.
      if (ref.read(schemaDiagramOpenProvider)) {
        ref.read(schemaZoomRequestProvider.notifier).request(zoomCommand);
      } else {
        final zoom = ref.read(zoomProvider.notifier);
        switch (zoomCommand) {
          case SchemaZoomCommand.zoomIn:
            zoom.zoomIn();
          case SchemaZoomCommand.zoomOut:
            zoom.zoomOut();
          case SchemaZoomCommand.actualSize || SchemaZoomCommand.fitToWindow:
            zoom.reset();
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS &&
        !keyboard.isShiftPressed &&
        !keyboard.isAltPressed) {
      // A browser keeps its own, which saves the page, unless the workbook
      // has a file the application can write: one on Google Drive.
      if (kIsWeb && ref.read(workbookDriveFileProvider) == null) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent) unawaited(saveWorkbook(context, ref));
      return KeyEventResult.handled;
    }
    final clipboardCommand = keyboard.isShiftPressed || keyboard.isAltPressed
        ? null
        : switch (key) {
            LogicalKeyboardKey.keyC => _ClipboardCommand.copy,
            LogicalKeyboardKey.keyX => _ClipboardCommand.cut,
            LogicalKeyboardKey.keyV => _ClipboardCommand.paste,
            _ => null,
          };
    if (clipboardCommand != null) {
      // A browser must get these keys: it then runs its own copy, cut or
      // paste command, the only moment when it lets the page read and write
      // the clipboard without asking the user.
      if (kIsWeb) return KeyEventResult.ignored;
      final clipboard = ref.read(cellClipboardProvider.notifier);
      // In a text, they copy, cut and paste that text.
      if (!clipboard.keysActOnCells) return KeyEventResult.ignored;
      if (event is KeyDownEvent) {
        unawaited(switch (clipboardCommand) {
          _ClipboardCommand.copy => clipboard.copyToSystemClipboard(),
          _ClipboardCommand.cut => clipboard.cutToSystemClipboard(),
          _ClipboardCommand.paste => clipboard.pasteFromSystemClipboard(),
        });
      }
      return KeyEventResult.handled;
    }
    final undo = key == LogicalKeyboardKey.keyZ && !keyboard.isShiftPressed;
    final redo =
        key == LogicalKeyboardKey.keyY ||
        (key == LogicalKeyboardKey.keyZ && keyboard.isShiftPressed);
    if (!undo && !redo) return KeyEventResult.ignored;
    // During input, or in a field that does not write to the workbook, it is
    // the typing that gets undone.
    if (!WorkbookFields.undoesWorkbook(FocusManager.instance.primaryFocus)) {
      return KeyEventResult.ignored;
    }
    final service = ref.read(workbookServiceProvider);
    undo ? service.undo() : service.redo();
    return KeyEventResult.handled;
  }
}

enum _ClipboardCommand { copy, cut, paste }

class _SheetBody extends ConsumerWidget {
  const _SheetBody({super.key, required this.sheet});

  final Sheet sheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(
      viewSpecProvider(sheet.id).select((spec) => spec.layout.kind),
    );
    // Rather than show the full view for an instant, before the default view
    // of the sheet is known.
    final savedViewsAreLoading = ref.watch(
      savedViewsProvider(sheet.id).select((views) => views.value == null),
    );
    if (savedViewsAreLoading) return const GridShimmer();
    return switch (kind) {
      LayoutKind.grid => SheetGrid(sheet: sheet),
      LayoutKind.kanban => KanbanBoard(sheet: sheet),
      LayoutKind.calendar => CalendarView(sheet: sheet),
      LayoutKind.timeline => TimelineView(sheet: sheet),
    };
  }
}

/// The sheet is laid out on a smaller (or larger) surface, then scaled up (or
/// down) to fill the room, which keeps clicks and scrolling accurate.
class _Zoomed extends StatelessWidget {
  const _Zoomed({required this.zoom, required this.child});

  final double zoom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (zoom == 1) return child;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth / zoom;
        final height = box.maxHeight / zoom;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: Transform.scale(
              scale: zoom,
              alignment: Alignment.topLeft,
              // Lines stay one screen pixel wide, zoom included.
              child: PixelScale(
                scale: MediaQuery.devicePixelRatioOf(context) * zoom,
                child: SizedBox(width: width, height: height, child: child),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar();

  /// Below this width, the buttons on the right keep only their icon.
  static const double _narrowWidth = 960;

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < _narrowWidth;
    return LinedBox(
      height: AppSizes.titleBarHeight,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: AppColors.surface,
      edges: const [Edges(bottom: Line(AppColors.gridLine))],
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: const AppIcon(AppIcons.logo, color: AppColors.surface),
          ),
          const SizedBox(width: 12),
          const WorkbookTitle(),
          const SizedBox(width: 2),
          const SaveWorkbookButton(),
          const SizedBox(width: 12),
          const VSeparator(),
          const SizedBox(width: 12),
          // In a window too narrow for all the menus, they scroll rather than
          // overflow.
          const Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: WorkbookMenuBar(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          const CollaborationButton(),
          const SizedBox(width: 4),
          const ConstraintViolationsButton(),
          const SizedBox(width: 4),
          _SchemaButton(showsLabel: !isNarrow),
          const SizedBox(width: 6),
          _AssistantButton(showsLabel: !isNarrow),
        ],
      ),
    );
  }
}

class _SchemaButton extends ConsumerWidget {
  const _SchemaButton({required this.showsLabel});

  final bool showsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isShown = ref.watch(schemaDiagramOpenProvider);
    final tooltip = isShown
        ? 'Revenir aux feuilles'
        : 'Afficher le schéma du classeur';
    final toggle = ref.read(schemaDiagramOpenProvider.notifier).toggle;
    if (!showsLabel) {
      return IconBtn(
        tooltip: tooltip,
        icon: AppIcons.schema,
        on: isShown,
        onPressed: toggle,
      );
    }
    return Tooltip(
      message: tooltip,
      child: BarButton(
        label: 'Schéma',
        icon: AppIcons.schema,
        dropdown: false,
        accent: isShown,
        onPressed: toggle,
      ),
    );
  }
}

class _AssistantButton extends ConsumerWidget {
  const _AssistantButton({required this.showsLabel});

  final bool showsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOpen = ref.watch(assistantPanelOpenProvider);
    final tooltip = isOpen ? 'Masquer l\'assistant' : 'Ouvrir l\'assistant';
    final toggle = ref.read(assistantPanelOpenProvider.notifier).toggle;
    if (!showsLabel) {
      return IconBtn(
        tooltip: tooltip,
        icon: AppIcons.assistant,
        on: isOpen,
        onPressed: toggle,
      );
    }
    return Tooltip(
      message: tooltip,
      child: BarButton(
        label: 'Assistant',
        icon: AppIcons.assistant,
        dropdown: false,
        accent: isOpen,
        onPressed: toggle,
      ),
    );
  }
}
