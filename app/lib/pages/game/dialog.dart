import 'dart:ui';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flame/components.dart' show Anchor;
import 'package:flame/widgets.dart' show SpriteWidget;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix_api/setonix_api.dart';

class GameDialogOverlay extends StatelessWidget {
  const GameDialogOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WorldBloc, ClientWorldState>(
      buildWhen: (previous, current) =>
          previous.world.dialogs.firstOrNull !=
              current.world.dialogs.firstOrNull ||
          previous.world.images != current.world.images,
      builder: (context, state) {
        final dialog = state.world.dialogs.firstOrNull;
        if (dialog == null) {
          return const SizedBox();
        }
        final image = state.world.images[dialog.image];
        return _GameDialogContent(dialog: dialog, image: image);
      },
    );
  }
}

class _GameDialogContent extends StatefulWidget {
  final GameDialog dialog;
  final Uint8List? image;

  const _GameDialogContent({required this.dialog, this.image});

  @override
  State<_GameDialogContent> createState() => _GameDialogContentState();
}

class _GameDialogContentState extends State<_GameDialogContent> {
  late GameDialogValue value;

  @override
  void initState() {
    super.initState();
    _initValue();
  }

  @override
  void didUpdateWidget(covariant _GameDialogContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dialog.id != widget.dialog.id) {
      _initValue();
    }
  }

  void _initValue() {
    var newValue = GameDialogValue();
    for (var i = 0; i < widget.dialog.components.length; i++) {
      final component = widget.dialog.components[i];
      if (component is GameDialogTextFieldComponent) {
        newValue = newValue.copyWith.values.put(
          component.idOrLabel,
          GameDialogTextFieldValue(value: '', component: i),
        );
      } else if (component is GameDialogCheckboxComponent) {
        newValue = newValue.copyWith.values.put(
          component.idOrLabel,
          GameDialogCheckboxValue(value: component.initialValue, component: i),
        );
      } else if (component is GameDialogDropdownComponent) {
        newValue = newValue.copyWith.values.put(
          component.idOrLabel,
          GameDialogDropdownValue(
            value:
                component.initialValue ??
                component.options.firstOrNull?.value ??
                '',
            component: i,
          ),
        );
      }
    }
    value = newValue;
  }

  void updateValue(GameDialogValue newValue) {
    setState(() {
      value = newValue;
    });
  }

  void submitValue([GameDialogValue? newValue]) {
    context.read<WorldBloc>().process(
      DialogCloseRequest(widget.dialog.id, newValue ?? value),
    );
  }

  Widget _actionLabel(GameDialogButton choice, double size) {
    final figure = choice.figure;
    final text = Text(choice.label, textAlign: TextAlign.center);
    if (figure == null) return text;
    final assets = context.read<WorldBloc>().state.assetManager;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        SizedBox.square(
          dimension: size,
          child: FutureBuilder(
            key: ValueKey(figure),
            future: assets.loadFigureSprite(
              figure.asset,
              figure.hidden ? null : figure.variation,
            ),
            builder: (_, snapshot) {
              final sprite = snapshot.data;
              if (sprite == null) return const SizedBox.shrink();
              return SpriteWidget(sprite: sprite, anchor: Anchor.center);
            },
          ),
        ),
        text,
      ],
    );
  }

  Widget _action(
    GameDialogButton choice, {
    required bool compact,
    required bool tile,
  }) {
    void submit() =>
        submitValue(value.copyWith(buttonPressed: choice.idOrLabel));
    final label = _actionLabel(choice, tile ? 48 : 32);
    if (!compact) return ElevatedButton(onPressed: submit, child: label);
    return FilledButton.tonal(
      onPressed: submit,
      style: tile
          ? FilledButton.styleFrom(
              padding: const EdgeInsets.all(12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            )
          : null,
      child: label,
    );
  }

  Widget _metrics() {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceAround,
        spacing: 16,
        runSpacing: 12,
        children: [
          for (final entry in widget.dialog.metrics.entries)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(entry.value, style: theme.textTheme.titleLarge),
                Text(entry.key, style: theme.textTheme.labelMedium),
              ],
            ),
        ],
      ),
    );
  }

  Widget _choiceDialog(List<GameDialogButton> choices, Widget cancel) {
    if (widget.dialog.metrics.isNotEmpty) {
      final reduced = MediaQuery.disableAnimationsOf(context);
      return TweenAnimationBuilder<double>(
        key: ValueKey(widget.dialog.id),
        tween: Tween(begin: 0, end: 1),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 350),
        curve: const Interval(0.3, 1, curve: Curves.easeOutCubic),
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Stack(
            children: [
              ModalBarrier(
                color: Colors.black54,
                onDismiss: () => submitValue(),
                semanticsLabel: AppLocalizations.of(context).cancel,
              ),
              Center(
                child: Transform.scale(scale: 0.94 + t * 0.06, child: child),
              ),
            ],
          ),
        ),
        child: AlertDialog(
          scrollable: true,
          title: Text(widget.dialog.title, textAlign: TextAlign.center),
          content: SizedBox(width: 320, child: _metrics()),
          actions: choices.isEmpty
              ? [cancel]
              : [
                  for (final choice in choices)
                    _action(choice, compact: true, tile: false),
                ],
        ),
      );
    }
    final tiles = choices.length > 1 && choices.every((c) => c.figure != null);
    final buttons = [
      for (final choice in choices) _action(choice, compact: true, tile: tiles),
    ];
    final rows = [
      for (final row in buttons.slices(tiles ? 2 : 1))
        Row(
          spacing: 8,
          children: [for (final button in row) Expanded(child: button)],
        ),
    ];
    return Stack(
      children: [
        ModalBarrier(
          color: Colors.black54,
          onDismiss: () => submitValue(),
          semanticsLabel: AppLocalizations.of(context).cancel,
        ),
        AlertDialog(
          title: Text(widget.dialog.title),
          scrollable: true,
          content: buttons.length > 1
              ? SizedBox(
                  width: 280,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: rows,
                  ),
                )
              : null,
          actions: [cancel, if (buttons.length == 1) buttons.single],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dialog = widget.dialog;
    final choices = dialog.actions;
    final cancel = TextButton(
      onPressed: () => submitValue(),
      child: Text(AppLocalizations.of(context).cancel),
    );
    if (dialog.image == null && dialog.components.isEmpty && choices != null) {
      return _choiceDialog(choices, cancel);
    }
    final header = widget.image == null
        ? null
        : Image.memory(widget.image!, height: 200);

    final isMobile = MediaQuery.of(context).size.width < LeapBreakpoints.medium;

    return Stack(
      children: [
        GestureDetector(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
            child: Container(color: Colors.black.withValues(alpha: 0.5)),
          ),
          onTap: () {
            submitValue();
          },
        ),
        ResponsiveAlertDialog(
          title: Text(widget.dialog.title),
          leading: IconButton.outlined(
            icon: const Icon(PhosphorIconsLight.x),
            onPressed: () => submitValue(),
          ),
          constraints: BoxConstraints(
            maxWidth: header == null
                ? LeapBreakpoints.medium
                : LeapBreakpoints.expanded,
          ),
          content: Row(
            children: [
              if (!isMobile && header != null) Expanded(child: header),
              Expanded(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.dialog.components.length + 1,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 12),
                  itemBuilder: (context, cIndex) {
                    if (cIndex == 0) {
                      return Column(
                        children: [
                          if (isMobile && header != null) header,
                          if (dialog.metrics.isNotEmpty) _metrics(),
                          Card.filled(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Icon(PhosphorIconsLight.warning),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      AppLocalizations.of(context)
                                          .thirdPartyContent,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }
                    cIndex--;
                    final component = widget.dialog.components[cIndex];
                    switch (component) {
                      case GameDialogMarkdownComponent():
                        return MarkdownWidget(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          markdownGenerator: MarkdownGenerator(
                            extensionSet: md.ExtensionSet(
                              md.ExtensionSet.gitHubWeb.blockSyntaxes,
                              <md.InlineSyntax>[
                                md.EmojiSyntax(),
                                ...md.ExtensionSet.gitHubWeb.inlineSyntaxes,
                              ],
                            ),
                          ),
                          data: component.content,
                        );
                      case GameDialogTextFieldComponent():
                        final multiline =
                            component.multiline && !component.password;
                        final initialValue = value
                            .getValue(component.idOrLabel)
                            .getAsString();
                        void updateComponent(String text) => updateValue(
                          value.copyWith.values.put(
                            component.idOrLabel,
                            GameDialogTextFieldValue(
                              value: text,
                              component: cIndex,
                            ),
                          ),
                        );
                        return TextFormField(
                          decoration: InputDecoration(
                            labelText: component.label,
                            hintText: component.placeholder,
                            filled: !multiline,
                            border: multiline
                                ? const OutlineInputBorder()
                                : null,
                          ),
                          maxLines: multiline ? null : 1,
                          obscureText: component.password,
                          initialValue: initialValue,
                          onChanged: updateComponent,
                        );
                      case GameDialogCheckboxComponent():
                        final initialValue = value.hasValue(component.idOrLabel)
                            ? value.getValue(component.idOrLabel).getAsBool()
                            : component.initialValue;
                        void updateComponent(bool? val) => updateValue(
                          value.copyWith.values.put(
                            component.idOrLabel,
                            GameDialogCheckboxValue(
                              value: val ?? false,
                              component: cIndex,
                            ),
                          ),
                        );
                        return CheckboxListTile(
                          title: Text(component.label),
                          value: initialValue,
                          onChanged: updateComponent,
                        );
                      case GameDialogDropdownComponent():
                        final initialValue = value.hasValue(component.idOrLabel)
                            ? value.getValue(component.idOrLabel).getAsString()
                            : component.initialValue ??
                                  component.options.firstOrNull?.value ??
                                  '';
                        void updateComponent(String? val) => updateValue(
                          value.copyWith.values.put(
                            component.idOrLabel,
                            GameDialogDropdownValue(
                              value: val ?? '',
                              component: cIndex,
                            ),
                          ),
                        );
                        return DropdownMenu<String>(
                          label: Text(component.label),
                          expandedInsets: EdgeInsets.symmetric(vertical: 4),
                          initialSelection: initialValue.isEmpty
                              ? null
                              : initialValue,
                          dropdownMenuEntries: component.options
                              .map(
                                (e) => DropdownMenuEntry(
                                  value: e.value,
                                  label: e.idOrLabel,
                                ),
                              )
                              .toList(),
                          onSelected: updateComponent,
                        );
                    }
                  },
                ),
              ),
            ],
          ),
          actions: [
            cancel,
            if (choices != null)
              for (final choice in choices)
                _action(choice, compact: false, tile: false)
            else
              ElevatedButton(
                onPressed: () => submitValue(),
                child: Text(AppLocalizations.of(context).save),
              ),
          ],
        ),
      ],
    );
  }
}
