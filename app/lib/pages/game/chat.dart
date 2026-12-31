import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:networker/networker.dart' show kAnyChannel;
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/hand/view.dart';
import 'package:setonix_api/setonix_api.dart';

class GameChatButton extends StatefulWidget {
  final bool open;
  final VoidCallback onPressed;

  const GameChatButton({
    super.key,
    required this.open,
    required this.onPressed,
  });

  @override
  State<GameChatButton> createState() => _GameChatButtonState();
}

class _GameChatButtonState extends State<GameChatButton> {
  int _unread = 0;

  @override
  void didUpdateWidget(covariant GameChatButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open) _unread = 0;
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<WorldBloc, ClientWorldState>(
        listenWhen: (previous, current) =>
            !widget.open &&
            current.messages.length > previous.messages.length &&
            current.messages.last.author != current.id,
        listener: (_, _) => setState(() => _unread++),
        child: IconButton(
          onPressed: widget.onPressed,
          isSelected: widget.open,
          tooltip: '${AppLocalizations.of(context).chat} (T)',
          icon: Badge.count(
            count: _unread,
            isLabelVisible: _unread > 0,
            child: const PhosphorIcon(PhosphorIconsLight.chat),
          ),
          selectedIcon: const PhosphorIcon(PhosphorIconsFill.chat),
        ),
      );
}

class GameChatOverlay extends StatefulWidget {
  final bool open, handVisible;
  final VoidCallback onClose;

  const GameChatOverlay({
    super.key,
    required this.open,
    required this.handVisible,
    required this.onClose,
  });

  @override
  State<GameChatOverlay> createState() => _GameChatOverlayState();
}

class _GameChatOverlayState extends State<GameChatOverlay> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  Timer? _previewTimer;
  final _preview = <ChatMessage>[];

  void _showPreview(BuildContext context, ClientWorldState state) {
    _previewTimer?.cancel();
    final message = state.messages.lastOrNull;
    setState(() {
      // Round results can arrive as several game messages in the same frame.
      if (message?.author != kAnyChannel ||
          _preview.lastOrNull?.author != kAnyChannel) {
        _preview.clear();
      }
      if (message != null) _preview.add(message);
      if (_preview.length > 3) _preview.removeAt(0);
    });
    if (_preview.isEmpty) return;
    _previewTimer = Timer(const Duration(seconds: 4), () {
      setState(_preview.clear);
    });
  }

  @override
  void didUpdateWidget(covariant GameChatOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open && !oldWidget.open) {
      _previewTimer?.cancel();
      _preview.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.open) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final message = _controller.text.trim();
    if (message.isEmpty) return;
    context.read<WorldBloc>().process(MessageRequest(message));
    _controller.clear();
    _focusNode.requestFocus();
  }

  String _author(ClientWorldState state, ChatMessage message) {
    final l10n = AppLocalizations.of(context);
    if (message.author == kAnyChannel) return l10n.game;
    if (message.author == state.id) return l10n.you;
    final player = state.world.serverState.players
        .where((p) => p.id == message.author)
        .firstOrNull;
    final name =
        player?.name ??
        state.multiplayer.state.userManager?.getUser(message.author)?.name;
    return name == null || name.trim().isEmpty
        ? l10n.defaultPlayerName(message.author)
        : name;
  }

  Widget _message(ClientWorldState state, ChatMessage message) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final game = message.author == kAnyChannel;
    final mine = !game && message.author == state.id;
    final (background, foreground) = switch (message.author) {
      kAnyChannel => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      _ when mine => (scheme.primaryContainer, scheme.onPrimaryContainer),
      _ => (scheme.surfaceContainerHigh, scheme.onSurface),
    };
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Material(
          color: background,
          elevation: 1,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (game) ...[
                      PhosphorIcon(
                        PhosphorIconsLight.gameController,
                        size: 16,
                        color: foreground,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        _author(state, message),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      TimeOfDay.fromDateTime(message.timestamp.toLocal())
                          .format(context),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ],
                ),
                Text(
                  message.content,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewCard(ClientWorldState state) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final game = _preview.last.author == kAnyChannel;
    final color = game ? scheme.onTertiaryContainer : scheme.onSurface;
    return Material(
      elevation: 2,
      color: game ? scheme.tertiaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final message in _preview)
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (identical(message, _preview.first))
                        TextSpan(
                          text: '${_author(state, message)}: ',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      TextSpan(text: message.content),
                    ],
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                  maxLines: identical(message, _preview.last) ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _input(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: scheme.surfaceContainerHigh,
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        textInputAction: TextInputAction.send,
        decoration: InputDecoration(
          hintText: l10n.message,
          filled: false,
          prefixIcon: IconButton(
            onPressed: widget.onClose,
            tooltip: l10n.close,
            icon: const Icon(PhosphorIconsLight.x),
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _controller,
            builder: (_, value, _) => IconButton(
              tooltip: l10n.sendMessage,
              onPressed: value.text.trim().isEmpty ? null : _submit,
              icon: const Icon(PhosphorIconsLight.paperPlaneRight),
            ),
          ),
          border: InputBorder.none,
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.open) {
      return BlocBuilder<WorldBloc, ClientWorldState>(
        buildWhen: (previous, current) =>
            previous.messages != current.messages ||
            previous.world.serverState.players !=
                current.world.serverState.players ||
            previous.id != current.id,
        builder: (_, state) => _layout(_chat(state)),
      );
    }
    return BlocListener<WorldBloc, ClientWorldState>(
      listenWhen: (previous, current) =>
          previous.messages.length != current.messages.length ||
          previous.messages.lastOrNull != current.messages.lastOrNull,
      listener: _showPreview,
      child: _preview.isEmpty
          ? const SizedBox.shrink()
          : IgnorePointer(
              child: _layout(_previewCard(context.read<WorldBloc>().state)),
            ),
    );
  }

  Widget _layout(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final handHeight = widget.handVisible
            ? GameHand.heightFor(height)
            : 0.0;
        return Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, handHeight + 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 390),
              child: child,
            ),
          ),
        );
      },
    );
  }

  Widget _chat(ClientWorldState state) => LayoutBuilder(
    builder: (context, constraints) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.messages.isNotEmpty)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * 0.4,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                reverse: true,
                padding: const EdgeInsets.only(bottom: 8),
                itemCount: state.messages.length,
                itemBuilder: (_, index) => _message(
                  state,
                  state.messages[state.messages.length - 1 - index],
                ),
              ),
            ),
          ),
        _input(context),
      ],
    ),
  );
}
