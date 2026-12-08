import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../../shared/providers.dart';

/// Lists the changes of the workbook that the history keeps, the most recent
/// first. A click on a step brings the workbook back to just after it, undoing
/// or redoing the steps in between. The button of a step undoes it alone: the
/// later steps stay, and that undoing becomes a new step.
class UndoHistoryButton extends ConsumerWidget {
  const UndoHistoryButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Popover(
    width: 320,
    anchorBuilder: (context, toggle, isOpen) => IconBtn(
      tooltip: 'Historique des modifications',
      icon: AppIcons.history,
      on: isOpen,
      onPressed: toggle,
    ),
    // The list stays open: the workbook changes behind it at each click.
    panelBuilder: (context, close) => const _Steps(),
  );
}

class _Steps extends ConsumerWidget {
  const _Steps();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:done, :undone) =
        ref.watch(undoEntriesProvider).value ??
        (done: const <HistoryEntry>[], undone: const <HistoryEntry>[]);
    final service = ref.read(workbookServiceProvider);
    final revertedEntries = {for (final entry in done) ?entry.revertedEntry};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Historique'),
        if (done.isEmpty && undone.isEmpty)
          const PanelNote('Aucune modification pour l\'instant.')
        else ...[
          for (final entry in undone.reversed)
            _Step(
              label: entry.label,
              detail: '${_time(entry.at)} · à rétablir',
              kind: _StepKind.undone,
              onTap: () => service.history.goTo(entry),
            ),
          for (final entry in done.reversed)
            _Step(
              label: entry.label,
              detail: revertedEntries.contains(entry)
                  ? '${_time(entry.at)} · annulée'
                  : _time(entry.at),
              kind: entry == done.last ? _StepKind.current : _StepKind.done,
              isReverted: revertedEntries.contains(entry),
              onTap: () => service.history.goTo(entry),
              onRevert: revertedEntries.contains(entry)
                  ? null
                  : () => service.revert(entry),
            ),
          _Step(
            label: 'Début de l\'historique',
            detail: 'Avant ces modifications',
            kind: done.isEmpty ? _StepKind.current : _StepKind.done,
            onTap: () => service.history.goTo(null),
          ),
          const PanelNote(
            'Un clic ramène le classeur juste après l\'étape choisie.',
          ),
        ],
      ],
    );
  }

  static String _time(DateTime at) =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
}

enum _StepKind {
  /// Before the current state.
  done,

  /// The workbook is as it was right after this step.
  current,

  /// Undone: redoing brings it back.
  undone,
}

class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.detail,
    required this.kind,
    required this.onTap,
    this.isReverted = false,
    this.onRevert,
  });

  final String label;

  /// When it happened, and whether it was undone.
  final String detail;
  final _StepKind kind;

  /// Undone alone by a later step.
  final bool isReverted;
  final VoidCallback onTap;

  /// `null` hides the button.
  final VoidCallback? onRevert;

  @override
  Widget build(BuildContext context) {
    final isCurrent = kind == _StepKind.current;
    final labelColor = switch (kind) {
      _StepKind.current => AppColors.accent,
      _StepKind.done when !isReverted => AppColors.text,
      _ => AppColors.textMuted,
    };
    return Material(
      color: isCurrent ? AppColors.accentTint : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              selected: isCurrent,
              child: AppInkWell(
                onTap: isCurrent ? null : onTap,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: labelColor,
                          fontWeight: isCurrent
                              ? FontWeight.w600
                              : FontWeight.w400,
                          decoration: isReverted
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onRevert case final revert?) ...[
            IconBtn(
              tooltip: 'Annuler seulement cette modification',
              icon: AppIcons.undo,
              size: AppSizes.smallControl,
              iconSize: 14,
              color: AppColors.textMuted,
              hoverColor: AppColors.hoverOnTint,
              onPressed: revert,
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }
}
