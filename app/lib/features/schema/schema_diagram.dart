import 'dart:math' as math;

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/double_tap.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import 'schema_layout.dart';
import 'schema_links.dart';
import 'schema_model.dart';
import 'schema_providers.dart';
import 'schema_table_box.dart';

/// The workbook drawn as a UML class diagram, in place of the sheets: one box
/// per sheet with its columns and their types, and one line per Reference
/// column, from the column to the sheet it is linked to.
///
/// A table is moved by dragging it, the whole diagram by dragging its
/// background, and the zoom follows the wheel, a pinch, the buttons, the
/// Affichage menu and its shortcuts. The simplest changes are made right
/// here: a double-click on the name of a sheet or of a column renames it, and
/// a click on a type opens the choice of types.
class SchemaDiagram extends ConsumerStatefulWidget {
  const SchemaDiagram({super.key});

  @override
  ConsumerState<SchemaDiagram> createState() => _SchemaDiagramState();
}

class _SchemaDiagramState extends ConsumerState<SchemaDiagram> {
  static const double _smallestScale = 0.2;
  static const double _largestScale = 2.5;
  static const double _zoomStep = 1.25;

  /// The viewer multiplies the zoom by e^(distance / this) when the wheel
  /// turns. With its default of 200, one notch of a mouse wheel, about 100
  /// points, nearly doubles the zoom; with this value it zooms by a step close
  /// to that of the buttons.
  static const double _wheelDistanceForZoomByE = 500;

  /// The surface the tables can be moved on. The automatic layout starts well
  /// inside it, so that there is room on every side.
  static const Size _surface = Size(20000, 20000);
  static const Offset _automaticLayoutCorner = Offset(8000, 8000);

  final _view = TransformationController();

  /// The second of two close clicks on the same name starts renaming it. A
  /// single click does nothing: it may be the start of a drag.
  final _doubleTap = DoubleTap();
  _Name? _lastNameTapped;
  _Name? _renamedName;

  /// True until the diagram has been fitted to the window once: after that,
  /// the user is the one who moves it.
  bool _awaitsFirstFit = true;
  Size _viewport = Size.zero;

  /// Frame of all the tables, without margin.
  Rect _tablesBounds = Rect.zero;

  /// The tables drawn last time: one that was not there is brought into view.
  /// `null` until the diagram is drawn once.
  Set<SheetId>? _drawnTables;

  /// What the diagram keeps showing while the workbook is being read again:
  /// the columns of a sheet just added take a moment to come, during which
  /// every table would otherwise disappear.
  WorkbookSchema? _lastCompleteSchema;

  @override
  void dispose() {
    _view.dispose();
    _doubleTap.dispose();
    super.dispose();
  }

  void _onNameTap(_Name name) {
    final completesADoubleTap = _doubleTap.tap() && _lastNameTapped == name;
    _lastNameTapped = name;
    if (completesADoubleTap) setState(() => _renamedName = name);
  }

  void _stopRenaming() {
    if (mounted) setState(() => _renamedName = null);
  }

  /// Every table in view, centered, never larger than life.
  void _fitToWindow() {
    if (_viewport.isEmpty || _tablesBounds.isEmpty) return;
    final framed = _tablesBounds.inflate(SchemaSpacing.margin);
    final scale = math
        .min(
          1.0,
          math.min(
            _viewport.width / framed.width,
            _viewport.height / framed.height,
          ),
        )
        .clamp(_smallestScale, _largestScale);
    final middle = _viewport.center(Offset.zero);
    _view.value = Matrix4.identity()
      ..translateByDouble(
        middle.dx - framed.center.dx * scale,
        middle.dy - framed.center.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
  }

  /// Around the middle of the window, which stays where it is.
  ///
  /// The depth is scaled like the width and the height: the viewer reads the
  /// zoom as the largest of the three scales.
  void _zoomTo(double scale) {
    final current = _view.value.getMaxScaleOnAxis();
    final change = scale.clamp(_smallestScale, _largestScale) / current;
    final middle = _viewport.center(Offset.zero);
    _view.value =
        (Matrix4.identity()
              ..translateByDouble(middle.dx, middle.dy, 0, 1)
              ..scaleByDouble(change, change, change, 1)
              ..translateByDouble(-middle.dx, -middle.dy, 0, 1))
            .multiplied(_view.value);
  }

  void _run(SchemaZoomCommand command) {
    final scale = _view.value.getMaxScaleOnAxis();
    switch (command) {
      case SchemaZoomCommand.zoomIn:
        _zoomTo(scale * _zoomStep);
      case SchemaZoomCommand.zoomOut:
        _zoomTo(scale / _zoomStep);
      case SchemaZoomCommand.actualSize:
        _zoomTo(1);
      case SchemaZoomCommand.fitToWindow:
        _fitToWindow();
    }
  }

  /// Moves the diagram just enough for [frame] to be in the window, at the
  /// current zoom. A frame larger than the window shows its top left corner.
  void _bringIntoView(Rect frame) {
    if (_viewport.isEmpty) return;
    const margin = SchemaSpacing.margin;
    final shown = MatrixUtils.transformRect(_view.value, frame);

    double shiftAlong(double start, double end, double windowExtent) {
      final fits = end - start + 2 * margin <= windowExtent;
      if (!fits || start < margin) return margin - start;
      if (end > windowExtent - margin) return windowExtent - margin - end;
      return 0;
    }

    final dx = shiftAlong(shown.left, shown.right, _viewport.width);
    final dy = shiftAlong(shown.top, shown.bottom, _viewport.height);
    if (dx == 0 && dy == 0) return;
    _view.value = (Matrix4.identity()..translateByDouble(dx, dy, 0, 1))
        .multiplied(_view.value);
  }

  /// A table that appears while the diagram is shown (a sheet added from the
  /// tabs or the menus, by the assistant, or brought back by undoing) may land
  /// outside the window: the diagram goes to it. When every table is new, the
  /// workbook was replaced, and the diagram is fitted again.
  void _showTablesAddedSinceLastDrawn(Map<SheetId, Rect> frames) {
    final drawnBefore = _drawnTables;
    _drawnTables = frames.keys.toSet();
    if (drawnBefore == null) return;
    final added = [
      for (final MapEntry(key: sheetId, value: frame) in frames.entries)
        if (!drawnBefore.contains(sheetId)) frame,
    ];
    if (added.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (added.length == frames.length) {
        _fitToWindow();
      } else {
        _bringIntoView(_boundsOf(added));
      }
    });
  }

  void _fitAfterThisFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitToWindow();
      });

  @override
  Widget build(BuildContext context) {
    ref.listen(schemaZoomRequestProvider, (_, request) {
      if (request != null) _run(request.command);
    });
    // The automatic layout puts the tables back where the diagram started:
    // the view follows them there.
    ref.listen(schemaTablePositionsProvider, (previous, positions) {
      if (positions.isEmpty && (previous?.isNotEmpty ?? false)) {
        _fitAfterThisFrame();
      }
    });

    final schema = _lastCompleteSchema =
        ref.watch(workbookSchemaProvider) ?? _lastCompleteSchema;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PixelHeight(child: _SchemaBar(schema: schema)),
        Expanded(
          child: ColoredBox(
            color: AppColors.calcSurface,
            child: schema == null
                ? const SizedBox.shrink()
                : LayoutBuilder(
                    builder: (context, constraints) =>
                        _buildDiagram(context, schema, constraints.biggest),
                  ),
          ),
        ),
      ],
    );
  }

  /// Where each table is drawn: where the user put it, or where the automatic
  /// layout puts it as long as no table was moved.
  Map<SheetId, Rect> _frames(WorkbookSchema schema, Map<SheetId, Size> sizes) {
    final kept = ref.watch(schemaTablePositionsProvider);
    if (kept.isEmpty) {
      return {
        for (final MapEntry(key: sheetId, value: frame) in layOutSchema(
          schema,
          sizes,
        ).tables.entries)
          sheetId: frame.shift(_automaticLayoutCorner),
      };
    }

    final frames = <SheetId, Rect>{
      for (final table in schema.tables)
        if (kept[table.sheet.id] case final position?)
          table.sheet.id: position & sizes[table.sheet.id]!,
    };
    // A sheet added since the tables were arranged goes to the right of them,
    // and stays there in turn.
    final added = <SheetId, Offset>{};
    var corner = frames.isEmpty
        ? _automaticLayoutCorner
        : _boundsOf(frames.values).topRight
              .translate(SchemaSpacing.betweenGroups, 0);
    for (final table in schema.tables) {
      final sheetId = table.sheet.id;
      if (frames.containsKey(sheetId)) continue;
      frames[sheetId] = corner & sizes[sheetId]!;
      added[sheetId] = corner;
      corner = corner.translate(
        0,
        sizes[sheetId]!.height + SchemaSpacing.betweenRows,
      );
    }
    if (added.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(schemaTablePositionsProvider.notifier).keep(added);
        }
      });
    }
    return frames;
  }

  static Rect _boundsOf(Iterable<Rect> frames) =>
      frames.reduce((bounds, frame) => bounds.expandToInclude(frame));

  /// The first table moved freezes all the others where they are.
  void _startMoving(Map<SheetId, Rect> frames) {
    if (ref.read(schemaTablePositionsProvider).isNotEmpty) return;
    ref.read(schemaTablePositionsProvider.notifier).keep({
      for (final MapEntry(key: sheetId, value: frame) in frames.entries)
        sheetId: frame.topLeft,
    });
  }

  /// Several moves of the pointer may come between two frames: each one
  /// starts from where the previous one left the table, not from where the
  /// table was last drawn.
  void _move(SheetId sheetId, Size size, Offset delta) {
    final position = ref.read(schemaTablePositionsProvider)[sheetId];
    if (position == null) return;
    final moved = position + delta;
    ref
        .read(schemaTablePositionsProvider.notifier)
        .moveTo(
          sheetId,
          Offset(
            moved.dx.clamp(0, _surface.width - size.width),
            moved.dy.clamp(0, _surface.height - size.height),
          ),
        );
  }

  /// A drag that starts on a table moves the table; one that starts on the
  /// background moves the diagram.
  Widget _buildTable(
    WorkbookSchema schema,
    SchemaTable table,
    Map<SheetId, Rect> frames,
  ) {
    final sheetId = table.sheet.id;
    final renamedHere = _renamedName?.sheetId == sheetId ? _renamedName : null;
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: GestureDetector(
        // The table follows the pointer from where it was pressed, not from
        // where the drag was recognized.
        dragStartBehavior: DragStartBehavior.down,
        // While one of its names is typed, a drag selects text in the field.
        onPanStart: renamedHere == null ? (_) => _startMoving(frames) : null,
        onPanUpdate: renamedHere == null
            ? (drag) => _move(sheetId, frames[sheetId]!.size, drag.delta)
            : null,
        child: SchemaTableBox(
          schema: schema,
          table: table,
          renamesSheet: renamedHere != null && renamedHere.columnId == null,
          renamedColumnId: renamedHere?.columnId,
          onSheetNameTap: () => _onNameTap((sheetId: sheetId, columnId: null)),
          onColumnNameTap: (column) =>
              _onNameTap((sheetId: sheetId, columnId: column.id)),
          onRenamingDone: _stopRenaming,
        ),
      ),
    );
  }

  Widget _buildDiagram(
    BuildContext context,
    WorkbookSchema schema,
    Size viewport,
  ) {
    final frames = _frames(schema, {
      for (final table in schema.tables)
        table.sheet.id: SchemaTableBox.sizeOf(context, schema, table),
    });
    _viewport = viewport;
    _tablesBounds = frames.isEmpty ? Rect.zero : _boundsOf(frames.values);
    if (_awaitsFirstFit && frames.isNotEmpty) {
      _awaitsFirstFit = false;
      _fitAfterThisFrame();
    }
    _showTablesAddedSinceLastDrawn(frames);

    return Stack(
      children: [
        Positioned.fill(
          child: InteractiveViewer(
            transformationController: _view,
            constrained: false,
            minScale: _smallestScale,
            maxScale: _largestScale,
            scaleFactor: _wheelDistanceForZoomByE,
            child: SizedBox.fromSize(
              size: _surface,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: SchemaLinksPainter(
                        schema: schema,
                        frames: frames,
                        multiplicityStyle: DefaultTextStyle.of(context).style
                            .merge(_multiplicityStyle),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                    ),
                  ),
                  for (final table in schema.tables)
                    if (frames[table.sheet.id] case final frame?)
                      Positioned.fromRect(
                        rect: frame,
                        child: _buildTable(schema, table, frames),
                      ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: _ZoomButtons(view: _view, onCommand: _run),
        ),
      ],
    );
  }
}

/// The name of a sheet, or of one of its columns.
typedef _Name = ({SheetId sheetId, ColumnId? columnId});

class _SchemaBar extends ConsumerWidget {
  const _SchemaBar({required this.schema});

  final WorkbookSchema? schema;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tableCount = schema?.tables.length ?? 0;
    final linkCount = schema?.links.length ?? 0;
    return LinedBox(
      height: AppSizes.viewBarHeight,
      color: AppColors.header,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      child: Row(
        children: [
          const AppIcon(AppIcons.schema, color: AppColors.textMuted),
          const SizedBox(width: 8),
          const Text(
            'Schéma du classeur',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$tableCount ${tableCount > 1 ? 'feuilles' : 'feuille'} · '
              '$linkCount ${linkCount > 1 ? 'liens' : 'lien'} — double-clic '
              'sur un nom pour le renommer, clic sur un type pour le changer',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(width: 12),
          if (ref.watch(schemaTablePositionsProvider).isNotEmpty) ...[
            Tooltip(
              message: 'Replacer toutes les tables automatiquement',
              child: BarButton(
                label: 'Disposition automatique',
                dropdown: false,
                onPressed: ref
                    .read(schemaTablePositionsProvider.notifier)
                    .reset,
              ),
            ),
            const SizedBox(width: 6),
          ],
          BarButton(
            label: 'Revenir aux feuilles',
            dropdown: false,
            onPressed: ref.read(schemaDiagramOpenProvider.notifier).close,
          ),
        ],
      ),
    );
  }
}

const _multiplicityStyle = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w500,
  color: AppColors.textMuted,
);

class _ZoomButtons extends StatelessWidget {
  const _ZoomButtons({required this.view, required this.onCommand});

  /// Read to show the current zoom.
  final TransformationController view;
  final void Function(SchemaZoomCommand command) onCommand;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.headerLine),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBtn(
            tooltip: 'Réduire le schéma',
            icon: AppIcons.minus,
            size: AppSizes.smallControl,
            onPressed: () => onCommand(SchemaZoomCommand.zoomOut),
          ),
          SizedBox(
            width: 48,
            child: ValueListenableBuilder(
              valueListenable: view,
              builder: (context, transform, _) => Text(
                '${(transform.getMaxScaleOnAxis() * 100).round()} %',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSubtle,
                ),
              ),
            ),
          ),
          IconBtn(
            tooltip: 'Agrandir le schéma',
            icon: AppIcons.plus,
            size: AppSizes.smallControl,
            onPressed: () => onCommand(SchemaZoomCommand.zoomIn),
          ),
          IconBtn(
            tooltip: 'Ajuster le schéma à la fenêtre',
            icon: AppIcons.fitToWindow,
            size: AppSizes.smallControl,
            onPressed: () => onCommand(SchemaZoomCommand.fitToWindow),
          ),
        ],
      ),
    );
  }
}
