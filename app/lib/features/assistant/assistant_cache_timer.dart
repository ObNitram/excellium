import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import 'assistant_chat.dart';

/// Tells how long the next message can still read the conversation from the
/// cache of the provider, and warns when it no longer can. Not shown as long
/// as nothing of the conversation is in the cache.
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
      return const _CacheLine(
        'Effort modifié : le prochain message renverra la conversation hors '
        'cache.',
      );
    }
    return _Countdown(expiresAt);
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown(this.expiresAt);

  final DateTime expiresAt;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  static const _warningPeriod = Duration(minutes: 1);

  Timer? _everySecond;

  /// Read again from the clock each time: the computer may have been asleep.
  Duration get _remaining => widget.expiresAt.difference(DateTime.now());

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_Countdown old) {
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
    if (_remaining <= Duration.zero) return;
    _everySecond = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remaining <= Duration.zero) timer.cancel();
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final remaining = _remaining;
    if (remaining <= Duration.zero) {
      return const _CacheLine(
        'Cache expiré : le prochain message renverra la conversation hors '
        'cache.',
      );
    }
    return remaining <= _warningPeriod
        ? _CacheLine(
            'Le cache expire dans ${_minutesAndSeconds(remaining)}',
            isWarning: true,
          )
        : _CacheLine('Cache actif encore ${_minutesAndSeconds(remaining)}');
  }
}

/// "4:07". A second that has started is still shown.
String _minutesAndSeconds(Duration duration) {
  final seconds = (duration.inMilliseconds / 1000).ceil();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _CacheLine extends StatelessWidget {
  const _CacheLine(this.text, {this.isWarning = false});

  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final color = isWarning ? AppColors.danger : AppColors.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Tooltip(
        message:
            'Tant que le cache est actif, le prochain message relit la '
            'conversation à prix réduit. Chaque requête relance le minuteur.',
        child: Row(
          children: [
            AppIcon(AppIcons.duration, size: 12, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12,
                  color: color,
                  fontWeight: isWarning ? FontWeight.w600 : FontWeight.w400,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
