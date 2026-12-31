import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/hand/view.dart';
import 'package:setonix_api/setonix_api.dart';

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
  ChatMessage? _preview;

  void _showPreview(BuildContext context, ClientWorldState state) {
    _previewTimer?.cancel();
    setState(() => _preview = state.messages.lastOrNull);
    if (_preview == null) return;
    _previewTimer = Timer(const Duration(seconds: 4), () {
      setState(() => _preview = null);
    });
  }

  @override
  void didUpdateWidget(covariant GameChatOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open && !oldWidget.open) {
      _previewTimer?.cancel();
      _preview = null;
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

  Widget _message(BuildContext context, ChatMessage message) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      heightFactor: 1,
      child: Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text:
                    '${AppLocalizations.of(context).defaultPlayerName(message.author)}: ',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              TextSpan(text: message.content),
            ],
          ),
          maxLines: widget.open ? null : 2,
          overflow: widget.open ? null : TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _input(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: scheme.surfaceContainerHigh,
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        decoration: InputDecoration(
          hintText: AppLocalizations.of(context).message,
          prefixIcon: IconButton(
            onPressed: widget.onClose,
            tooltip: AppLocalizations.of(context).close,
            icon: const Icon(PhosphorIconsLight.x),
          ),
          suffixIcon: IconButton(
            onPressed: _submit,
            icon: const Icon(PhosphorIconsLight.paperPlaneRight),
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
      final messages = context.select((WorldBloc bloc) => bloc.state.messages);
      return _layout(_chat(messages));
    }
    final preview = _preview;
    return BlocListener<WorldBloc, ClientWorldState>(
      listenWhen: (previous, current) =>
          previous.messages.lastOrNull != current.messages.lastOrNull,
      listener: _showPreview,
      child: preview == null
          ? const SizedBox.shrink()
          : IgnorePointer(child: _layout(_message(context, preview))),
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

  Widget _chat(List<ChatMessage> messages) => LayoutBuilder(
    builder: (context, constraints) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (messages.isNotEmpty)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * 0.4,
              ),
              child: SingleChildScrollView(
                reverse: true,
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    for (final message
                        in messages.reversed.take(4).toList().reversed)
                      _message(context, message),
                  ],
                ),
              ),
            ),
          ),
        _input(context),
      ],
    ),
  );
}
