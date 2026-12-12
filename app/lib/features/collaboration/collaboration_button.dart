import 'package:excellium_collaboration/excellium_collaboration.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import 'collaboration.dart';
import 'collaboration_dialogs.dart';

/// In the title bar: a button that shares the workbook, then the people in
/// the room, each in their color. A click opens the code of the room and its
/// participants.
class CollaborationButton extends ConsumerWidget {
  const CollaborationButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(collaborationProvider.notifier);
    final state = ref.watch(collaborationProvider);
    if (!notifier.isOffered) return const SizedBox.shrink();
    if (state == null) {
      return IconBtn(
        key: const Key('share-workbook'),
        tooltip: 'Partager le classeur pour le modifier à plusieurs',
        icon: AppIcons.people,
        onPressed: () => shareWorkbook(context, ref),
      );
    }
    if (state.status == CollaborationStatus.ended) {
      return IconBtn(
        key: const Key('share-workbook'),
        tooltip: [
          _endExplanation(state.end),
          'Ce classeur n\'est plus modifié qu\'ici. Cliquez pour masquer ce '
              'message.',
        ].join('\n'),
        icon: AppIcons.people,
        color: AppColors.textMuted,
        onPressed: notifier.dismissEnd,
      );
    }
    return Popover(
      width: 300,
      anchorBuilder: (context, toggle, isOpen) => Tooltip(
        message: _statusExplanation(state),
        child: Material(
          color: isOpen ? AppColors.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: AppInkWell(
            key: const Key('shared-workbook'),
            onTap: toggle,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: AppSizes.control,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIcon(
                    AppIcons.people,
                    color: state.status == CollaborationStatus.connected
                        ? AppColors.accent
                        : AppColors.textMuted,
                  ),
                  if (state.others.isNotEmpty) const SizedBox(width: 6),
                  for (final participant in state.others.take(4))
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: ParticipantBadge(participant: participant),
                    ),
                  if (state.others.length > 4)
                    Text(
                      '+${state.others.length - 4}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      panelBuilder: (_, close) => _SharingPanel(close: close),
    );
  }
}

String _statusExplanation(CollaborationState state) => switch (state.status) {
  CollaborationStatus.connecting => 'Connexion au partage…',
  CollaborationStatus.synchronizing => 'Réception du classeur de l\'hôte…',
  CollaborationStatus.reconnecting =>
    'Connexion perdue : nouvel essai dans quelques secondes. Vos '
        'modifications attendent d\'être envoyées.',
  CollaborationStatus.connected ||
  CollaborationStatus.ended => switch (state.others.length) {
    0 => 'Classeur partagé : personne d\'autre pour l\'instant',
    1 => 'Classeur partagé avec 1 personne',
    final count => 'Classeur partagé avec $count personnes',
  },
};

String _endExplanation(CollaborationEnd? end) => switch (end) {
  CollaborationEnd.stoppedByHost => 'L\'hôte a arrêté le partage.',
  CollaborationEnd.roomNotFound =>
    'Aucun classeur n\'est partagé avec ce code, ou son partage est terminé.',
  CollaborationEnd.incompatibleVersion =>
    'Le partage utilise une autre version d\'Excellium : cette copie ne '
        'peut plus le suivre.',
  CollaborationEnd.left || null => 'Le partage est terminé.',
};

/// The initials of a participant on their color.
class ParticipantBadge extends StatelessWidget {
  const ParticipantBadge({super.key, required this.participant});

  final Participant participant;

  static const double size = 20;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: colorOf(participant),
      shape: BoxShape.circle,
      border: Border.all(color: AppColors.surface, width: 1.5),
    ),
    child: Text(
      _initialsOf(displayedNameOf(participant)),
      style: const TextStyle(
        fontSize: 9,
        fontWeight: FontWeight.w600,
        color: AppColors.surface,
        height: 1,
      ),
    ),
  );
}

String _initialsOf(String name) {
  final words = name.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
  return [for (final word in words.take(2)) word.characters.first.toUpperCase()]
      .join();
}

class _SharingPanel extends ConsumerWidget {
  const _SharingPanel({required this.close});

  final VoidCallback close;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(collaborationProvider);
    if (state == null) return const SizedBox.shrink();
    final relay = ref.read(collaborationProvider.notifier).relayInUse;
    final invitation = relay == null
        ? null
        : ref.read(relayAccessProvider)?.invitationAddress(state.room, relay);
    final me = state.me;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('CLASSEUR PARTAGÉ', style: AppText.panelTitle),
          const SizedBox(height: 6),
          Text(
            state.isHost
                ? 'Votre copie fait référence : les modifications de chacun '
                      'passent par elle.'
                : 'Vos modifications passent par la copie de l\'hôte.',
            style: AppText.help,
          ),
          const SizedBox(height: 10),
          // Read aloud or typed by the others: shown whole.
          _CopyableLine(
            label: 'Code',
            value: sharingCode(state.room, relay),
            maxLines: null,
          ),
          if (invitation != null)
            _CopyableLine(label: 'Adresse', value: invitation.toString()),
          const SizedBox(height: 8),
          const Divider(height: 1, color: AppColors.gridLine),
          const SizedBox(height: 4),
          if (me != null)
            _ParticipantLine(participant: me, isMe: true, onTap: null),
          for (final participant in state.others)
            _ParticipantLine(
              participant: participant,
              isMe: false,
              onTap: participant.sheetId == null
                  ? null
                  : () {
                      close();
                      goTo(ref, participant);
                    },
            ),
          const SizedBox(height: 4),
          const Divider(height: 1, color: AppColors.gridLine),
          const SizedBox(height: 4),
          PanelItem(
            label: state.isHost ? 'Arrêter le partage' : 'Quitter le partage',
            danger: state.isHost,
            onTap: () {
              close();
              ref.read(collaborationProvider.notifier).leave();
            },
          ),
        ],
      ),
    );
  }
}

class _CopyableLine extends StatelessWidget {
  const _CopyableLine({
    required this.label,
    required this.value,
    this.maxLines = 1,
  });

  final String label;
  final String value;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 56,
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ),
      Expanded(
        child: SelectableText(
          value,
          maxLines: maxLines,
          style: AppText.mono.copyWith(color: AppColors.text),
        ),
      ),
      IconBtn(
        tooltip: 'Copier',
        icon: AppIcons.copy,
        size: AppSizes.smallControl,
        onPressed: () => Clipboard.setData(ClipboardData(text: value)),
      ),
    ],
  );
}

class _ParticipantLine extends StatelessWidget {
  const _ParticipantLine({
    required this.participant,
    required this.isMe,
    required this.onTap,
  });

  final Participant participant;
  final bool isMe;

  /// Shows where the participant is; `null` when unknown, and for oneself.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final details = [if (isMe) 'vous', if (participant.isHost) 'hôte'];
    final line = Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          if (isMe)
            const AppIcon(AppIcons.people, color: AppColors.accent)
          else
            ParticipantBadge(participant: participant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              displayedNameOf(participant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: AppColors.text),
            ),
          ),
          if (details.isNotEmpty)
            Text(
              details.join(', '),
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
        ],
      ),
    );
    if (onTap == null) return line;
    return Tooltip(
      message: 'Aller à l\'endroit où est ${displayedNameOf(participant)}',
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: AppInkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: line,
        ),
      ),
    );
  }
}
