import 'dart:math' as math;

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../shared/app_icons.dart';
import '../../shared/app_ink_well.dart';
import '../../shared/controls.dart';
import '../../shared/pixel_lines.dart';
import '../../shared/popover.dart';
import 'api_key_dialog.dart';
import 'api_key_store.dart';
import 'assistant_cache_timer.dart';
import 'assistant_chat.dart';
import 'assistant_effort_button.dart';
import 'assistant_failure_text.dart';
import 'assistant_history_button.dart';
import 'assistant_token_usage_button.dart';

/// The conversation with the assistant, on the right of the workbook. Its
/// left edge is dragged to set its width; a double-click on the edge restores
/// the default width.
class AssistantPanel extends ConsumerWidget {
  const AssistantPanel({super.key});

  static const double _defaultWidth = 380;

  /// In a narrow window, the workbook keeps more than half of the width, as
  /// long as the user did not choose otherwise.
  static const double _largestDefaultShareOfTheWindow = 0.45;

  /// However far the edge is dragged, the workbook stays in sight.
  static const double _largestChosenShareOfTheWindow = 0.7;

  /// Below it, the header and the message field no longer fit.
  static const double _narrowestChosenWidth = 280;

  /// Where the pointer grabs the edge, inside the panel.
  static const double _edgeGripWidth = 6;

  static double _widthIn(double windowWidth, {required double? chosenWidth}) {
    if (chosenWidth == null) {
      return math.min(
        _defaultWidth,
        windowWidth * _largestDefaultShareOfTheWindow,
      );
    }
    final widest = windowWidth * _largestChosenShareOfTheWindow;
    final narrowest = math.min(_narrowestChosenWidth, widest);
    return math.max(narrowest, math.min(chosenWidth, widest));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiKey = ref.watch(anthropicApiKeyProvider);
    final chat = ref.watch(assistantChatProvider);
    final windowWidth = MediaQuery.sizeOf(context).width;
    final width = _widthIn(
      windowWidth,
      chosenWidth: ref.watch(assistantPanelWidthProvider),
    );
    return LinedBox(
      width: width,
      color: AppColors.surface,
      edges: const [Edges(left: Line(AppColors.headerLine))],
      child: Stack(
        fit: StackFit.expand,
        children: [
          _content(apiKey, chat),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: _edgeGripWidth,
            child: _EdgeGrip(
              panelWidth: width,
              // What is kept is what the window allows: a width asked far
              // beyond would come back when the window grows.
              onDragged: (askedWidth) => ref
                  .read(assistantPanelWidthProvider.notifier)
                  .choose(_widthIn(windowWidth, chosenWidth: askedWidth)),
              onDoubleTap: ref
                  .read(assistantPanelWidthProvider.notifier)
                  .backToDefault,
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(AsyncValue<String?> apiKey, AssistantChatState chat) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PixelHeight(child: _Header()),
          Expanded(
            child: switch (apiKey) {
              AsyncData(value: null) => const _ApiKeyRequest(
                message:
                    'Pour décrire ou modifier le classeur à votre place, '
                    'l\'assistant a besoin de votre clé API Anthropic.',
              ),
              AsyncData() =>
                chat.entries.isEmpty
                    ? const _Suggestions()
                    : _Conversation(
                        entries: chat.entries,
                        pendingConfirmation: chat.pendingConfirmation,
                      ),
              AsyncError(:final error) => _ApiKeyRequest(
                message: 'La clé API enregistrée n\'a pas pu être lue : $error',
              ),
              AsyncLoading() => const SizedBox.shrink(),
            },
          ),
          if (apiKey.value != null) const _MessageField(),
        ],
      );
}

/// The left edge of the panel, which the pointer drags sideways.
class _EdgeGrip extends StatefulWidget {
  const _EdgeGrip({
    required this.panelWidth,
    required this.onDragged,
    required this.onDoubleTap,
  });

  final double panelWidth;

  /// With the width the pointer asks for, which may be beyond what the window
  /// allows.
  final ValueChanged<double> onDragged;
  final VoidCallback onDoubleTap;

  @override
  State<_EdgeGrip> createState() => _EdgeGripState();
}

class _EdgeGripState extends State<_EdgeGrip> {
  bool _hovered = false;

  /// Where the pointer and the width were when the edge was grabbed: the edge
  /// then follows the pointer, even after it went past a limit and came back.
  ({double pointerX, double panelWidth})? _grab;

  void _release() {
    if (_grab != null) setState(() => _grab = null);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: 'Régler la largeur de l\'assistant',
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        // Resizing the panel leaves the message, or the cell, being typed as
        // it is: on desktop, a click anywhere else would take the focus away
        // from its field.
        child: TextFieldTapRegion(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // The edge moves as far as the pointer since it was pressed, not
            // since the drag was recognized.
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (details) => setState(
              () => _grab = (
                pointerX: details.globalPosition.dx,
                panelWidth: widget.panelWidth,
              ),
            ),
            onHorizontalDragUpdate: (details) {
              final grab = _grab;
              if (grab == null) return;
              // The panel is on the right: dragging to the left widens it.
              widget.onDragged(
                grab.panelWidth + grab.pointerX - details.globalPosition.dx,
              );
            },
            onHorizontalDragEnd: (_) => _release(),
            onHorizontalDragCancel: _release,
            onDoubleTap: widget.onDoubleTap,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 3,
                height: double.infinity,
                child: ColoredBox(
                  color: _hovered || _grab != null
                      ? AppColors.accent
                      : Colors.transparent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(assistantChatProvider);
    final chosenModel = ref.watch(chosenAssistantModelProvider);
    final models = ref.watch(assistantEngineProvider).models;
    return LinedBox(
      height: AppSizes.styleBarHeight,
      padding: const EdgeInsets.only(left: 14, right: 6),
      edges: const [Edges(bottom: Line(AppColors.gridLine))],
      child: Row(
        children: [
          const Text(
            'Assistant',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
          // In a narrow panel, the name of the model is what gets shortened.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Popover(
                width: 240,
                anchorBuilder: (context, toggle, isOpen) => DropButton(
                  tooltip: 'Modèle',
                  label: chosenModel.label,
                  color: AppColors.textSubtle,
                  onPressed: toggle,
                ),
                panelBuilder: (context, close) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final model in models)
                      PanelItem(
                        label: model.label,
                        selected: model == chosenModel,
                        onTap: () {
                          close();
                          ref
                              .read(chosenModelAndEffortProvider.notifier)
                              .chooseModel(model);
                        },
                      ),
                    if (chat.entries.isNotEmpty)
                      const PanelNote(
                        'Changer de modèle commence une nouvelle conversation.',
                      ),
                  ],
                ),
              ),
            ),
          ),
          const AssistantHistoryButton(),
          IconBtn(
            tooltip: 'Nouvelle conversation',
            icon: AppIcons.plus,
            onPressed: chat.entries.isEmpty
                ? null
                : ref.read(assistantChatProvider.notifier).startNewConversation,
          ),
          IconBtn(
            tooltip: 'Fermer l\'assistant',
            icon: AppIcons.close,
            onPressed: ref.read(assistantPanelOpenProvider.notifier).close,
          ),
        ],
      ),
    );
  }
}

class _ApiKeyRequest extends StatelessWidget {
  const _ApiKeyRequest({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => showApiKeyDialog(context),
            child: const Text('Saisir la clé API…'),
          ),
        ],
      ),
    );
  }
}

class _Suggestions extends ConsumerWidget {
  const _Suggestions();

  static const _requests = [
    'De quoi est constitué ce classeur ?',
    'Ajoute une colonne « Statut » de type catégorie à cette feuille.',
    'Crée une feuille « Clients » avec les colonnes Nom, Ville et Chiffre '
        'd\'affaires.',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              'Posez une question sur le classeur ou demandez une '
              'modification : l\'assistant lit les feuilles et agit dessus. '
              'Ctrl+Z annule ce qu\'il a fait.',
              style: AppText.help,
            ),
          ),
          for (final request in _requests)
            Material(
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: AppColors.headerLine),
              ),
              child: AppInkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () =>
                    ref.read(assistantChatProvider.notifier).send(request),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Text(
                    request,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Conversation extends StatefulWidget {
  const _Conversation({required this.entries, this.pendingConfirmation});

  final List<ChatEntry> entries;

  /// Asked at the end of the reply in progress, the last entry.
  final ToolConfirmation? pendingConfirmation;

  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation> {
  final _scroll = ScrollController();

  /// The reader who scrolled back up is not pulled down by what arrives.
  bool get _showsTheEnd =>
      !_scroll.hasClients ||
      _scroll.position.pixels >= _scroll.position.maxScrollExtent - 48;

  @override
  void didUpdateWidget(_Conversation old) {
    super.didUpdateWidget(old);
    if (!_showsTheEnd) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      child: ListView.separated(
        controller: _scroll,
        padding: const EdgeInsets.all(14),
        itemCount: widget.entries.length,
        separatorBuilder: (_, _) => const SizedBox(height: 14),
        itemBuilder: (context, index) => switch (widget.entries[index]) {
          UserMessage(:final text) => _UserBubble(text),
          final AssistantReply reply => _Reply(
            reply,
            pendingConfirmation: index == widget.entries.length - 1
                ? widget.pendingConfirmation
                : null,
          ),
        },
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.accentTint12,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(text, style: _messageStyle),
      ),
    );
  }
}

const _messageStyle = TextStyle(
  fontSize: 13,
  height: 1.45,
  color: AppColors.text,
);

class _Reply extends ConsumerWidget {
  const _Reply(this.reply, {this.pendingConfirmation});

  final AssistantReply reply;
  final ToolConfirmation? pendingConfirmation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failure = reply.failure;
    // Between two tool calls, and before the first word, the model is working
    // without anything to show for it.
    final isWaitingForTheModel =
        reply.isInProgress &&
        failure == null &&
        switch (reply.parts.lastOrNull) {
          null => true,
          ReplyToolCall(:final status) => status != ToolCallStatus.running,
          ReplyText() => false,
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        for (final part in reply.parts)
          switch (part) {
            ReplyText(:final text) => Text(text.trim(), style: _messageStyle),
            final ReplyToolCall call => _ToolCallLine(call),
          },
        if (isWaitingForTheModel)
          const _ActivityLine(
            leading: _Spinner(),
            label: 'L\'assistant réfléchit…',
          ),
        if (pendingConfirmation case final confirmation?)
          _ConfirmationBox(
            confirmation,
            onAnswer: ({required approved}) => ref
                .read(assistantChatProvider.notifier)
                .answerConfirmation(approved: approved),
          ),
        if (failure != null)
          _FailureBox(
            message: assistantFailureMessage(
              failure,
              ref.watch(chosenAssistantModelProvider),
            ),
            onChangeApiKey: failure.kind == AssistantFailureKind.invalidApiKey
                ? () => showApiKeyDialog(context)
                : null,
          ),
      ],
    );
  }
}

class _ToolCallLine extends StatelessWidget {
  const _ToolCallLine(this.call);

  final ReplyToolCall call;

  @override
  Widget build(BuildContext context) => switch (call.status) {
    ToolCallStatus.running => _ActivityLine(
      leading: const _Spinner(),
      label: '${call.activityLabel}…',
    ),
    ToolCallStatus.succeeded => _ActivityLine(
      leading: const AppIcon(
        AppIcons.check,
        size: 12,
        color: AppColors.textMuted,
      ),
      label: call.activityLabel,
    ),
    // The model is told why, and usually tries again in another way.
    ToolCallStatus.failed => _ActivityLine(
      leading: const AppIcon(
        AppIcons.close,
        size: 12,
        color: AppColors.textMuted,
      ),
      label: '${call.activityLabel} (échec)',
    ),
    ToolCallStatus.declined => _ActivityLine(
      leading: const AppIcon(
        AppIcons.close,
        size: 12,
        color: AppColors.textMuted,
      ),
      label: '${call.activityLabel} (vous avez annulé)',
    ),
  };
}

class _ActivityLine extends StatelessWidget {
  const _ActivityLine({required this.leading, required this.label});

  final Widget leading;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox.square(dimension: 12, child: leading),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const CircularProgressIndicator(
    strokeWidth: 1.5,
    color: AppColors.textMuted,
  );
}

/// The tool that asks waits for the answer: nothing else happens meanwhile.
class _ConfirmationBox extends StatelessWidget {
  const _ConfirmationBox(this.confirmation, {required this.onAnswer});

  final ToolConfirmation confirmation;
  final void Function({required bool approved}) onAnswer;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.header,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.headerLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            confirmation.question,
            style: _messageStyle.copyWith(fontWeight: FontWeight.w600),
          ),
          if (confirmation.detail.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(confirmation.detail, style: AppText.help),
          ],
          const SizedBox(height: 10),
          // Buttons are not part of the text one may select and copy.
          SelectionContainer.disabled(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                TextButton(
                  onPressed: () => onAnswer(approved: false),
                  child: const Text('Annuler'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.danger,
                  ),
                  onPressed: () => onAnswer(approved: true),
                  child: Text(confirmation.confirmLabel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FailureBox extends StatelessWidget {
  const _FailureBox({required this.message, this.onChangeApiKey});

  final String message;
  final VoidCallback? onChangeApiKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.danger),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: _messageStyle.copyWith(color: AppColors.danger)),
          if (onChangeApiKey != null) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: onChangeApiKey,
              child: const Text('Modifier la clé API…'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Enter sends the message; Shift+Enter starts a new line.
class _MessageField extends ConsumerStatefulWidget {
  const _MessageField();

  @override
  ConsumerState<_MessageField> createState() => _MessageFieldState();
}

class _MessageFieldState extends ConsumerState<_MessageField> {
  final _input = TextEditingController();
  late final FocusNode _focus = FocusNode(onKeyEvent: _onKey);

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter || HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    // While a text is being composed (an accent, an input method), Enter
    // belongs to the composition.
    if (_input.value.composing.isValid) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _send();
    return KeyEventResult.handled;
  }

  void _send() {
    final chat = ref.read(assistantChatProvider);
    if (chat.isReplying || _input.text.trim().isEmpty) return;
    ref.read(assistantChatProvider.notifier).send(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final isReplying = ref.watch(
      assistantChatProvider.select((chat) => chat.isReplying),
    );
    return LinedBox(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
      edges: const [Edges(top: Line(AppColors.gridLine))],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Semantics(
                  label: 'Message à l\'assistant',
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 6,
                    textInputAction: TextInputAction.newline,
                    style: _messageStyle,
                    decoration: const InputDecoration(
                      hintText: 'Votre demande…',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (isReplying)
                IconBtn(
                  tooltip: 'Arrêter la réponse',
                  icon: AppIcons.stop,
                  bordered: true,
                  onPressed: ref
                      .read(assistantChatProvider.notifier)
                      .stopReplying,
                )
              else
                IconBtn(
                  tooltip: 'Envoyer',
                  icon: AppIcons.send,
                  bordered: true,
                  onPressed: _input.text.trim().isEmpty ? null : _send,
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: AssistantEffortButton()),
                    AssistantCacheTimer(),
                  ],
                ),
              ),
              Flexible(flex: 2, child: AssistantTokenUsageButton()),
            ],
          ),
        ],
      ),
    );
  }
}
