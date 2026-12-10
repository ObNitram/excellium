import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';
import '../grid/cell_format.dart';
import '../grid/column_type_ui.dart';
import '../grid/grid_providers.dart';
import 'view_providers.dart';

class ViewBar extends ConsumerStatefulWidget {
  const ViewBar({super.key, required this.sheet});

  final Sheet sheet;

  @override
  ConsumerState<ViewBar> createState() => _ViewBarState();
}

class _ViewBarState extends ConsumerState<ViewBar> {
  final _nameController = TextEditingController();
  bool _naming = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save(ViewSpec spec) async {
    await ref
        .read(workbookServiceProvider)
        .saveView(widget.sheet.id, spec, name: _nameController.text);
    if (!mounted) return;
    _nameController.clear();
    setState(() => _naming = false);
  }

  @override
  Widget build(BuildContext context) {
    final sheetId = widget.sheet.id;
    final spec = ref.watch(viewSpecProvider(sheetId));
    final view = ref.read(viewSpecProvider(sheetId).notifier);
    final matched = ref.watch(matchedViewProvider(sheetId));
    final saved = ref.watch(savedViewsProvider(sheetId)).value ?? const [];
    final defaultView = saved.where((view) => view.isDefault).firstOrNull;
    void setDefaultView(ViewId? viewId) =>
        ref.read(workbookServiceProvider).setDefaultView(sheetId, viewId);
    final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
    final rows = ref.watch(rowsProvider(sheetId)).value ?? const [];
    final shown = ref.watch(visibleRowsProvider(sheetId));
    final keyColumn = ref.watch(layoutKeyColumnProvider(sheetId));
    final byId = {for (final column in columns) column.id: column};
    final full = spec.normalized.isFull;
    final hidden = [
      for (final column in columns)
        if (spec.hiddenColumnIds.contains(column.id)) column,
    ];
    final groupColumn = ref.watch(groupColumnProvider(sheetId));
    final groupable = [
      for (final column in columns)
        if (canGroupBy(column.type)) column,
    ];
    final hasCriteria =
        !spec.query.isEmpty || hidden.isNotEmpty || groupColumn != null;
    final kind = spec.layout.kind;

    final items = <(String, VoidCallback)>[
      if (spec.query.sort case final sort?)
        if (byId[sort.columnId] case final column?)
          (
            'Trié par ${column.label}, '
                '${sort.ascending ? 'croissant' : 'décroissant'}',
            view.clearSort,
          ),
      for (final entry in spec.query.activeFilters.entries)
        if (byId[entry.key] case final column?)
          (
            _describe(ref, column, entry.value),
            () => view.setFilter(column.id, null),
          ),
    ];

    return LinedBox(
      constraints: const BoxConstraints(minHeight: 40),
      // 1 more point at the bottom, for the line.
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 7),
      color: AppColors.header,
      edges: const [Edges(bottom: Line(AppColors.headerLine))],
      // As in the mockup: menus and criteria on the left, number of rows and
      // actions pushed to the right.
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Popover(
                  anchorBuilder: (context, toggle, _) => BarButton(
                    icon: AppIcons.filter,
                    prefix: 'Vue : ',
                    label:
                        matched?.name ??
                        (full ? 'complète' : 'non enregistrée'),
                    strong: true,
                    onPressed: toggle,
                  ),
                  panelBuilder: (context, close) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PanelTitle('Vues de la feuille'),
                      PanelItem(
                        label: 'Vue complète',
                        selected: full,
                        // With no saved view, there is no other view to open
                        // the sheet on.
                        trailing: saved.isEmpty
                            ? null
                            : Transform.translate(
                                offset: const Offset(6, 0),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _DefaultViewStar(
                                      viewName: 'la vue complète',
                                      isDefault: defaultView == null,
                                      onChoose: () => setDefaultView(null),
                                    ),
                                    // Lines up the star with those of the
                                    // saved views, left of their delete button.
                                    const SizedBox(width: _panelButtonSize),
                                  ],
                                ),
                              ),
                        onTap: () {
                          view.reset();
                          close();
                        },
                      ),
                      if (saved.isEmpty)
                        const PanelNote(
                          'Aucune vue enregistrée pour cette feuille.',
                        ),
                      for (final entry in saved)
                        PanelItem(
                          label: entry.name,
                          selected: entry.id == matched?.id,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (entry.id == matched?.id) ...[
                                const AppIcon(
                                  AppIcons.check,
                                  color: AppColors.accent,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Transform.translate(
                                offset: const Offset(6, 0),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _DefaultViewStar(
                                      viewName: entry.name,
                                      isDefault: entry.isDefault,
                                      // A second click opens the sheet on the
                                      // full view again.
                                      onChoose: () => setDefaultView(
                                        entry.isDefault ? null : entry.id,
                                      ),
                                    ),
                                    IconBtn(
                                      tooltip: 'Supprimer la vue ${entry.name}',
                                      icon: AppIcons.closeBold,
                                      iconSize: 12,
                                      size: _panelButtonSize,
                                      onPressed: () => ref
                                          .read(workbookServiceProvider)
                                          .deleteView(entry.id),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          onTap: () {
                            view.apply(entry.spec);
                            close();
                          },
                        ),
                    ],
                  ),
                ),
                Popover(
                  width: 220,
                  anchorBuilder: (context, toggle, _) => BarButton(
                    icon: _layoutIcon(kind),
                    label: 'Affichage : ${_layoutLabel(kind)}',
                    onPressed: toggle,
                  ),
                  panelBuilder: (context, close) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PanelTitle('Type d\'affichage'),
                      for (final option in LayoutKind.values)
                        PanelItem(
                          icon: _layoutIcon(option),
                          label: _layoutLabel(option),
                          selected: option == kind,
                          onTap: () {
                            view.setLayout(ViewLayout(option));
                            close();
                          },
                        ),
                    ],
                  ),
                ),
                Popover(
                  anchorBuilder: (context, toggle, _) => BarButton(
                    icon: AppIcons.columns,
                    label: hidden.isEmpty
                        ? 'Colonnes'
                        : 'Colonnes : ${hidden.length} '
                              '${hidden.length > 1 ? 'masquées' : 'masquée'}',
                    onPressed: toggle,
                  ),
                  panelBuilder: (context, close) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PanelTitle(
                        'Colonnes affichées',
                        trailing: PanelAction(
                          label: 'Tout afficher',
                          onPressed: view.showAllColumns,
                        ),
                      ),
                      for (final column in columns)
                        CheckRow(
                          checked: !spec.hiddenColumnIds.contains(column.id),
                          icon: column.type.icon,
                          label: columnTitle(column),
                          detail: column.type.label,
                          // The last visible column cannot be hidden.
                          onChanged: (show) {
                            if (!show && hidden.length >= columns.length - 1) {
                              return;
                            }
                            view.setHidden(column.id, hidden: !show);
                          },
                        ),
                    ],
                  ),
                ),
                if (kind == LayoutKind.grid || kind == LayoutKind.timeline)
                  Popover(
                    width: 260,
                    anchorBuilder: (context, toggle, _) => BarButton(
                      label: groupColumn == null
                          ? 'Regrouper'
                          : 'Regroupé par : ${columnTitle(groupColumn)}',
                      onPressed: toggle,
                    ),
                    panelBuilder: (context, close) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const PanelTitle('Regrouper les lignes par'),
                        PanelItem(
                          label: 'Aucun regroupement',
                          selected: groupColumn == null,
                          onTap: () {
                            view.setGroupBy(null);
                            close();
                          },
                        ),
                        if (groupable.isEmpty)
                          const PanelNote(
                            'Aucune colonne de type Catégorie ou Référence dans '
                            'cette feuille.',
                          ),
                        for (final column in groupable)
                          PanelItem(
                            label: columnTitle(column),
                            selected: column.id == groupColumn?.id,
                            onTap: () {
                              view.setGroupBy(column.id);
                              close();
                            },
                          ),
                      ],
                    ),
                  ),
                if (kind != LayoutKind.grid)
                  Popover(
                    width: 260,
                    anchorBuilder: (context, toggle, _) => BarButton(
                      label:
                          '${kind == LayoutKind.kanban ? 'Étapes' : 'Date'} : '
                          '${keyColumn == null ? 'aucune colonne' : columnTitle(keyColumn)}',
                      onPressed: toggle,
                    ),
                    panelBuilder: (context, close) {
                      final candidates = [
                        for (final column in columns)
                          if (isLayoutKeyCandidate(kind, column)) column,
                      ];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PanelTitle(
                            kind == LayoutKind.kanban
                                ? 'Colonne des étapes'
                                : 'Colonne de date',
                          ),
                          if (candidates.isEmpty)
                            PanelNote(
                              kind == LayoutKind.kanban
                                  ? 'Aucune colonne de type '
                                        '« ${ColumnType.singleCategory.label} »,'
                                        ' ni de référence 1 – n, dans cette '
                                        'feuille.'
                                  : 'Aucune colonne de type '
                                        '« ${ColumnType.date.label} » ou '
                                        '« ${ColumnType.event.label} » dans '
                                        'cette feuille.',
                            ),
                          for (final column in candidates)
                            PanelItem(
                              label: columnTitle(column),
                              selected: column.id == keyColumn?.id,
                              onTap: () {
                                view.setLayout(ViewLayout(kind, column.id));
                                close();
                              },
                            ),
                        ],
                      );
                    },
                  ),
                for (final (label, remove) in items)
                  _Criterion(label: label, onRemove: remove),
              ],
            ),
          ),
          if (spec.query.activeFilters.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              _count(
                shown.where((row) => !row.isEmpty).length,
                rows.where((row) => !row.isEmpty).length,
              ),
              style: const TextStyle(fontSize: 12, color: AppColors.textSubtle),
            ),
          ],
          if (!full && matched == null && !_naming) ...[
            const SizedBox(width: 8),
            BarButton(
              label: 'Enregistrer la vue',
              icon: AppIcons.bookmark,
              dropdown: false,
              accent: true,
              onPressed: () => setState(() => _naming = true),
            ),
          ],
          if (!full && matched == null && _naming) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 180,
              height: _controlHeight,
              child: TextField(
                controller: _nameController,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                textAlignVertical: TextAlignVertical.center,
                decoration: const InputDecoration(
                  hintText: 'Nom de la vue',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onSubmitted: (_) => _save(spec),
              ),
            ),
            const SizedBox(width: 6),
            FilledButton(
              style: _compact.copyWith(
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
              onPressed: () => _save(spec),
              child: const Text('Enregistrer'),
            ),
            const SizedBox(width: 6),
            TextButton(
              style: _compact.copyWith(
                foregroundColor: const WidgetStatePropertyAll(
                  AppColors.textSubtle,
                ),
                textStyle: const WidgetStatePropertyAll(
                  TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              onPressed: () => setState(() => _naming = false),
              child: const Text('Annuler'),
            ),
          ],
          if (hasCriteria) ...[
            const SizedBox(width: 8),
            TextButton(
              style: _compact,
              onPressed: view.clearCriteria,
              child: const Text('Tout effacer'),
            ),
          ],
        ],
      ),
    );
  }

  /// All the elements of the bar have the same height, so that the bar does not
  /// change size (and the grid does not jump) when a criterion appears.
  static const double _controlHeight = 28;

  /// The star and the delete button of each view of the panel.
  static const double _panelButtonSize = 28;

  static final ButtonStyle _compact = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, _controlHeight)),
    maximumSize: const WidgetStatePropertyAll(
      Size(double.infinity, _controlHeight),
    ),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
  );

  static String _count(int shown, int total) =>
      '$shown ${shown > 1 ? 'lignes affichées' : 'ligne affichée'} sur $total';

  static String _layoutLabel(LayoutKind kind) => switch (kind) {
    LayoutKind.grid => 'Grille',
    LayoutKind.kanban => 'Kanban',
    LayoutKind.calendar => 'Calendrier',
    LayoutKind.timeline => 'Chronologie',
  };

  static AppIconData _layoutIcon(LayoutKind kind) => switch (kind) {
    LayoutKind.grid => AppIcons.grid,
    LayoutKind.kanban => AppIcons.kanban,
    LayoutKind.calendar => AppIcons.calendar,
    LayoutKind.timeline => AppIcons.timeline,
  };

  /// For example "Statut est En cours ou À faire".
  static String _describe(WidgetRef ref, ColumnDef column, FilterSpec filter) {
    final name = column.label;
    String range(String? min, String? max) {
      if (min != null && max != null) return '$name entre $min et $max';
      return min != null ? '$name ≥ $min' : '$name ≤ $max';
    }

    switch (filter) {
      case TextContains(:final query):
        return '$name contient « ${query.trim()} »';
      case NumberRange(:final min, :final max):
        String? show(double? v) => v == null
            ? null
            : formatCell(
                NumberValue(v),
                column.type,
                quantityUnit: column.quantityUnit,
              );
        return range(show(min), show(max));
      case DateRange(:final from, :final to):
        String? show(DateValue? v) =>
            v == null ? null : formatCell(v, ColumnType.date);
        return range(show(from), show(to));
      case DurationRange(:final min, :final max):
        String? show(Duration? v) => v == null
            ? null
            : formatCell(DurationValue(v), ColumnType.duration);
        return range(show(min), show(max));
      case CategoryAnyOf(:final categoryIds):
        final names = [
          for (final category in column.categories)
            if (categoryIds.contains(category.id)) category.name,
        ];
        return '$name est ${names.join(' ou ')}';
      case BoolIs(:final value):
        return '$name est ${value ? 'Vrai' : 'Faux'}';
      case ReferenceAnyOf(:final rowIds):
        final target = column.reference?.targetSheetId;
        final labels = target == null
            ? const <RowId, String>{}
            : ref.watch(rowLabelsProvider(target));
        return '$name est '
            '${rowIds.map((id) => labels[id] ?? 'Ligne supprimée').join(' ou ')}';
    }
  }
}

/// Filled for the view the sheet opens on, outlined for the others.
class _DefaultViewStar extends StatelessWidget {
  const _DefaultViewStar({
    required this.viewName,
    required this.isDefault,
    required this.onChoose,
  });

  /// "Suivi", or "la vue complète".
  final String viewName;
  final bool isDefault;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    return IconBtn(
      tooltip: isDefault
          ? 'Vue par défaut : la feuille s\'ouvre sur $viewName'
          : 'Ouvrir la feuille sur $viewName par défaut',
      icon: isDefault ? AppIcons.starFilled : AppIcons.star,
      iconSize: 14,
      size: _ViewBarState._panelButtonSize,
      color: isDefault ? AppColors.accent : AppColors.textMuted,
      onPressed: onChoose,
    );
  }
}

class _Criterion extends StatelessWidget {
  const _Criterion({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: AppSizes.smallControl,
      padding: const EdgeInsets.only(left: 10, right: 2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.fieldBorder),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 2),
          IconBtn(
            tooltip: 'Retirer : $label',
            icon: AppIcons.closeBold,
            iconSize: 12,
            size: 22,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
