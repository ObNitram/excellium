import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/controls.dart';
import '../../shared/popover.dart';
import '../grid/cell_format.dart';
import 'assistant_chat.dart';

/// Shows how many tokens the conversation consumed, and opens the detail.
class AssistantTokenUsageButton extends ConsumerWidget {
  const AssistantTokenUsageButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total = ref.watch(
      assistantChatProvider.select((chat) => chat.tokens.totalTokens),
    );
    return Popover(
      width: 480,
      above: true,
      anchorBuilder: (context, toggle, isOpen) => DropButton(
        tooltip: 'Tokens utilisés par la conversation',
        label: '${_shortCount(total)} ${total < 2 ? 'token' : 'tokens'}',
        color: AppColors.textSubtle,
        onPressed: toggle,
      ),
      panelBuilder: (context, close) => const _TokenUsagePanel(),
    );
  }
}

/// Follows the reply being written while it is open.
class _TokenUsagePanel extends ConsumerWidget {
  const _TokenUsagePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(assistantChatProvider);
    final exchanges = _exchangesOf(chat.entries);
    final measured = _measured(exchanges);
    final requests = [
      for (final exchange in measured) ...exchange.reply.requests,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Tokens de la conversation'),
        if (measured.isEmpty)
          const PanelNote('Aucun token compté pour l\'instant.')
        else ...[
          _Totals(
            chat.tokens,
            requestCount: requests.length,
            isComplete: requests.every((request) => request.isComplete),
          ),
          const PanelDivider(),
          const SizedBox(height: 4),
          const _ReplyDetailButton(),
        ],
        if (requests.any((request) => !request.isComplete))
          const PanelNote(
            '≥ : requête en cours ou interrompue, dont la sortie n\'est pas '
            'entièrement comptée.',
          ),
        if (exchanges.any(
          (exchange) =>
              exchange.reply.requests.isEmpty && !exchange.reply.isInProgress,
        ))
          const PanelNote(
            'Les réponses sans décompte (antérieures au suivi des tokens, ou '
            'en échec avant d\'avoir commencé) ne sont pas incluses.',
          ),
      ],
    );
  }
}

/// The detail is long: it opens on demand, on the left of the totals, where
/// it has the height of the window.
class _ReplyDetailButton extends StatelessWidget {
  const _ReplyDetailButton();

  @override
  Widget build(BuildContext context) => Popover(
    width: 480,
    opensLeftOfEnclosingPanel: true,
    anchorBuilder: (context, toggle, isOpen) => PanelItem(
      icon: AppIcons.chevronLeft,
      iconSize: 10,
      label: 'Détail par réponse',
      onTap: toggle,
    ),
    panelBuilder: (context, close) => const _ReplyDetailPanel(),
  );
}

/// Follows the reply being written while it is open.
class _ReplyDetailPanel extends ConsumerWidget {
  const _ReplyDetailPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(
      assistantChatProvider.select((chat) => chat.entries),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PanelTitle('Détail par réponse'),
        for (final exchange in _measured(_exchangesOf(entries)))
          _ExchangeDetail(exchange),
      ],
    );
  }
}

typedef _Exchange = ({int number, String request, AssistantReply reply});

/// Without the replies that have no count: they keep their number.
List<_Exchange> _measured(List<_Exchange> exchanges) => [
  for (final exchange in exchanges)
    if (exchange.reply.requests.isNotEmpty) exchange,
];

List<_Exchange> _exchangesOf(List<ChatEntry> entries) {
  final exchanges = <_Exchange>[];
  var request = '';
  for (final entry in entries) {
    switch (entry) {
      case UserMessage(:final text):
        request = text;
      case final AssistantReply reply:
        exchanges.add((
          number: exchanges.length + 1,
          request: request,
          reply: reply,
        ));
    }
  }
  return exchanges;
}

class _Totals extends StatelessWidget {
  const _Totals(
    this.tokens, {
    required this.requestCount,
    required this.isComplete,
  });

  final AssistantTokenUsage tokens;
  final int requestCount;
  final bool isComplete;

  @override
  Widget build(BuildContext context) {
    final inputTokens = tokens.inputTokens;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Column(
        children: [
          _TotalLine('Entrée', _count(inputTokens)),
          _TotalLine(
            'hors cache',
            _count(tokens.uncachedInputTokens),
            isPart: true,
          ),
          _TotalLine(
            'écrite dans le cache',
            _count(tokens.cacheWriteTokens),
            isPart: true,
          ),
          _TotalLine(
            'lue dans le cache',
            inputTokens == 0
                ? _count(tokens.cacheReadTokens)
                : '${_count(tokens.cacheReadTokens)} '
                      '(${(100 * tokens.cacheReadTokens / inputTokens).round()} %)',
            isPart: true,
          ),
          _TotalLine(
            'Sortie',
            _count(tokens.outputTokens, isComplete: isComplete),
          ),
          if (tokens.thinkingTokens case final thinkingTokens?)
            _TotalLine(
              'dont réflexion',
              _count(thinkingTokens, isComplete: isComplete),
              isPart: true,
            ),
          _TotalLine(
            requestCount < 2
                ? 'Total (1 requête)'
                : 'Total (${_count(requestCount)} requêtes)',
            _count(tokens.totalTokens, isComplete: isComplete),
            isStrong: true,
          ),
        ],
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine(
    this.label,
    this.value, {
    this.isPart = false,
    this.isStrong = false,
  });

  final String label;
  final String value;

  /// Already counted in the line above it.
  final bool isPart;
  final bool isStrong;

  @override
  Widget build(BuildContext context) {
    final style = _figureStyle.copyWith(
      fontSize: 13,
      color: isPart ? AppColors.textMuted : AppColors.text,
      fontWeight: isStrong ? FontWeight.w600 : FontWeight.w400,
    );
    return Padding(
      padding: EdgeInsets.only(left: isPart ? 14 : 0, top: 2, bottom: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _ExchangeDetail extends StatelessWidget {
  const _ExchangeDetail(this.exchange);

  final _Exchange exchange;

  @override
  Widget build(BuildContext context) {
    final requests = exchange.reply.requests;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Text(
            '${exchange.number}. '
            '${exchange.request.replaceAll(RegExp(r'\s+'), ' ').trim()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
          Table(
            columnWidths: const {0: FlexColumnWidth(0.7)},
            children: [
              _row(const [
                'Requête',
                'Hors cache',
                'Écrit',
                'Lu',
                'Sortie',
                'Total',
              ], color: AppColors.textMuted),
              for (final (index, request) in requests.indexed)
                _row([
                  '${index + 1}',
                  ..._figures(request.tokens, isComplete: request.isComplete),
                ]),
              if (requests.length > 1)
                _row([
                  'Total',
                  ..._figures(
                    exchange.reply.tokens,
                    isComplete: requests.every((request) => request.isComplete),
                  ),
                ], weight: FontWeight.w600),
            ],
          ),
        ],
      ),
    );
  }

  static List<String> _figures(
    AssistantTokenUsage tokens, {
    required bool isComplete,
  }) => [
    _count(tokens.uncachedInputTokens),
    _count(tokens.cacheWriteTokens),
    _count(tokens.cacheReadTokens),
    _count(tokens.outputTokens, isComplete: isComplete),
    _count(tokens.totalTokens, isComplete: isComplete),
  ];

  static TableRow _row(
    List<String> cells, {
    Color color = AppColors.text,
    FontWeight weight = FontWeight.w400,
  }) => TableRow(
    children: [
      for (final (index, cell) in cells.indexed)
        Padding(
          padding: EdgeInsets.fromLTRB(index == 0 ? 0 : 6, 2, 0, 2),
          // A cut number would read as another one.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: index == 0
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: Text(
              cell,
              maxLines: 1,
              style: _figureStyle.copyWith(color: color, fontWeight: weight),
            ),
          ),
        ),
    ],
  );
}

const _figureStyle = TextStyle(
  fontSize: 12,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// "9 876", "642 k", "1,13 M": rounded down, so that it fits in the narrowest
/// panel. The exact figures are in the detail.
String _shortCount(int tokens) => switch (tokens) {
  < 10000 => _count(tokens),
  < 1000000 => '${_count(tokens ~/ 1000)} k',
  _ => '${formatAmount((tokens ~/ 10000) / 100, decimals: 2)} M',
};

String _count(int tokens, {bool isComplete = true}) =>
    '${isComplete ? '' : '≥ '}${formatAmount(tokens.toDouble())}';
