import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/providers.dart';
import 'assistant_chat.dart';

/// How many minutes the next message can still read the conversation from the
/// cache of the provider. Discreet on purpose: the explanations are in the
/// tooltip. Not shown as long as nothing of the conversation is in the cache.
class AssistantCacheTimer extends ConsumerWidget {
  const AssistantCacheTimer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:expiresAt, :effort) = ref.watch(
      assistantChatProvider.select(
        (chat) => (
          expiresAt: chat.cacheExpiresAt,
          effort: chat.lastMeasuredReply?.effort,
        ),
      ),
    );
    if (expiresAt == null) return const SizedBox.shrink();
    // The provider does not find in its cache what was sent with another
    // effort.
    if (effort != ref.watch(chosenAssistantEffortProvider)) {
      return const _Clock(
        tooltip:
            'Effort modifié : le prochain message renverra la conversation '
            'hors cache.',
      );
    }
    return _RemainingMinutes(expiresAt, clock: ref.watch(clockProvider));
  }
}

class _RemainingMinutes extends StatefulWidget {
  const _RemainingMinutes(this.expiresAt, {required this.clock});

  final DateTime expiresAt;
  final DateTime Function() clock;

  @override
  State<_RemainingMinutes> createState() => _RemainingMinutesState();
}

class _RemainingMinutesState extends State<_RemainingMinutes> {
  Timer? _everySecond;

  /// `null` once the cache has expired.
  int? _wholeMinutes;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_RemainingMinutes old) {
    super.didUpdateWidget(old);
    if (old.expiresAt != widget.expiresAt) _start();
  }

  @override
  void dispose() {
    _everySecond?.cancel();
    super.dispose();
  }

  void _start() {
    _everySecond?.cancel();
    _wholeMinutes = _readClock();
    if (_wholeMinutes == null) return;
    // The clock is read every second rather than once a minute: the computer
    // may have been asleep meanwhile.
    _everySecond = Timer.periodic(const Duration(seconds: 1), (timer) {
      final wholeMinutes = _readClock();
      if (wholeMinutes == null) timer.cancel();
      if (wholeMinutes != _wholeMinutes) {
        setState(() => _wholeMinutes = wholeMinutes);
      }
    });
  }

  int? _readClock() {
    final remaining = widget.expiresAt.difference(widget.clock());
    return remaining > Duration.zero ? remaining.inMinutes : null;
  }

  @override
  Widget build(BuildContext context) => switch (_wholeMinutes) {
    null => const _Clock(
      tooltip:
          'Cache expiré : le prochain message renverra la conversation hors '
          'cache.',
    ),
    final wholeMinutes => _Clock(
      label: wholeMinutes == 0 ? '<1m' : '${wholeMinutes}m',
      tooltip:
          'Cache actif jusqu\'à ${_timeOfDay(widget.expiresAt)} : d\'ici là, '
          'le prochain message relit la conversation à prix réduit. Chaque '
          'requête repousse cette échéance.',
    ),
  };
}

/// "14:05".
String _timeOfDay(DateTime at) =>
    '${at.hour}:${at.minute.toString().padLeft(2, '0')}';

class _Clock extends StatelessWidget {
  const _Clock({required this.tooltip, this.label});

  final String tooltip;

  /// `null` when the next message will not read the cache.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final color = label == null ? AppColors.disabled : AppColors.textMuted;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        label: tooltip,
        excludeSemantics: true,
        child: Container(
          height: AppSizes.control,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              AppIcon(AppIcons.duration, size: 14, color: color),
              if (label != null)
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
