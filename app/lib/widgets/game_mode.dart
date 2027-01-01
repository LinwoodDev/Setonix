import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

/// Search the loaded translations and match the number of people joining.
class GameModeFilters {
  final String _query;
  final int? _count;
  final Widget? controls;
  final VoidCallback clear;

  GameModeFilters(this._query, this._count, this.controls, this.clear);

  static final _separators = RegExp(r"[\s'’\-]+");

  static String _normalize(String text) =>
      text.toLowerCase().replaceAll(_separators, '');

  bool matches(String label, [String? description, ModePlayers? players]) {
    final count = _count;
    if (count != null) {
      if (players == null) return false;
      if (count < 5 && players.min > count) return false;
      if (players.max != null && players.max! < count) return false;
    }
    return _query.isEmpty ||
        _normalize(label).contains(_query) ||
        description != null && _normalize(description).contains(_query);
  }

  Widget empty(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(loc.noGames, textAlign: TextAlign.center),
          if (_count != null || _query.isNotEmpty)
            TextButton(onPressed: clear, child: Text(loc.clearFilters)),
        ],
      ),
    );
  }
}

class GameModeSearch extends StatefulWidget {
  final int modeCount;
  final bool playerFilters;
  final Widget Function(GameModeFilters filters) builder;

  const GameModeSearch({
    super.key,
    required this.modeCount,
    required this.playerFilters,
    required this.builder,
  });

  @override
  State<GameModeSearch> createState() => _GameModeSearchState();
}

class _GameModeSearchState extends State<GameModeSearch> {
  final _controller = TextEditingController();
  int? _players;

  void _clear() => setState(() {
    _controller.clear();
    _players = null;
  });

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.modeCount <= 8) {
      return widget.builder(GameModeFilters('', null, null, _clear));
    }
    final loc = AppLocalizations.of(context);
    final field = SearchBar(
      controller: _controller,
      hintText: loc.search,
      leading: const Icon(PhosphorIconsLight.magnifyingGlass),
      elevation: const WidgetStatePropertyAll(0),
      constraints: const BoxConstraints(minHeight: 48),
      onChanged: (_) => setState(() {}),
      trailing: [
        if (_controller.text.isNotEmpty)
          IconButton(
            tooltip: loc.clear,
            icon: const Icon(PhosphorIconsLight.x),
            onPressed: () => setState(_controller.clear),
          ),
      ],
    );
    final selected = widget.playerFilters ? _players : null;
    final chips = [
      for (final count in <int?>[null, 1, 2, 3, 4, 5])
        ChoiceChip(
          label: Text(
            count == null
                ? loc.all
                : count == 5
                ? '5+'
                : '$count',
            semanticsLabel: switch (count) {
              null => '${loc.players} · ${loc.all}',
              5 => loc.gamesForLargerGroups,
              _ => loc.gamesForPlayers(count),
            },
          ),
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          selected: selected == count,
          showCheckmark: false,
          onSelected: (active) => setState(() {
            _players = active ? count : null;
          }),
        ),
    ];
    final controls = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!widget.playerFilters) return field;
          final width = constraints.maxWidth;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final filters = Wrap(
            spacing: width < 345 ? 0 : 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (width >= 320)
                Icon(PhosphorIconsLight.users, semanticLabel: loc.players),
              ...chips,
            ],
          );
          if (width >= 300 + 390 * scale) {
            return Row(
              spacing: 16,
              children: [
                Expanded(child: field),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width - 300),
                  child: filters,
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [field, filters],
          );
        },
      ),
    );
    return widget.builder(
      GameModeFilters(
        GameModeFilters._normalize(_controller.text),
        selected,
        controls,
        _clear,
      ),
    );
  }
}

/// Build only the visible rows. Each row grows with its longest description,
/// including at large font sizes and for translated or custom pack titles.
class GameModeGrid extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const GameModeGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final target = 188 * scale.clamp(1.0, 2.0);
      final columns = ((constraints.crossAxisExtent + gap) / (target + gap))
          .round()
          .clamp(1, 6);
      return SliverList.separated(
        itemCount: (itemCount + columns - 1) ~/ columns,
        separatorBuilder: (_, _) => const SizedBox(height: gap),
        itemBuilder: (context, row) {
          final first = row * columns;
          return IntrinsicHeight(
            child: Row(
              spacing: gap,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = first; i < first + columns; i++)
                  if (i < itemCount)
                    Expanded(child: itemBuilder(context, i))
                  else
                    const Spacer(),
              ],
            ),
          );
        },
      );
    },
  );
}

class GameModeThumbnail extends StatelessWidget {
  final PackItem<GameMode>? mode;
  final bool sandbox, multiplayer;
  final double? iconSize;
  final BoxFit fit;

  const GameModeThumbnail({
    super.key,
    this.mode,
    this.sandbox = false,
    this.multiplayer = false,
    this.iconSize,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    if (multiplayer) return const _MultiplayerThumbnail();
    if (sandbox) return const _SandboxThumbnail();
    final scheme = ColorScheme.of(context);
    final bytes = _previewBytes();
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: bytes == null
            ? Center(
                child: Icon(
                  PhosphorIconsLight.paintBrushBroad,
                  size: iconSize ?? 44,
                ),
              )
            : Image.memory(
                bytes,
                fit: fit,
                filterQuality: FilterQuality.none,
                isAntiAlias: false,
              ),
      ),
    );
  }

  Uint8List? _previewBytes() {
    final mode = this.mode;
    final preview = mode?.item.preview;
    if (preview == null || preview.isEmpty) return null;
    final path = preview.startsWith('$kPackTexturesPath/')
        ? preview.substring(kPackTexturesPath.length + 1)
        : preview;
    return mode?.pack.getTexture(path);
  }
}

class _SandboxThumbnail extends StatelessWidget {
  const _SandboxThumbnail();

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: scheme.primaryContainer,
        child: Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              PhosphorIconsFill.cubeTransparent,
              size: 38,
              color: scheme.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _MultiplayerThumbnail extends StatelessWidget {
  const _MultiplayerThumbnail();

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.of(context);
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: scheme.primaryContainer,
        child: Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              PhosphorIconsFill.usersThree,
              size: 38,
              color: scheme.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class GameModePlayerCount extends StatelessWidget {
  final ModePlayers players;

  const GameModePlayerCount({super.key, required this.players});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final range = switch (players.max) {
      null => '${players.min}+',
      final max when max == players.min => '$max',
      final max => '${players.min}–$max',
    };
    final message = [
      '${loc.players} · $range',
      if (players.recommended case final count?)
        loc.playerRecommendation(count),
    ].join('\n');
    final colors = ColorScheme.of(context);
    return Tooltip(
      message: message,
      excludeFromSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Icon(
                  players.max == 1
                      ? PhosphorIconsFill.user
                      : PhosphorIconsFill.users,
                  size: 16,
                  color: colors.onSurface,
                ),
                Text(
                  range,
                  semanticsLabel: message,
                  style: TextTheme.of(context).labelMedium
                      ?.copyWith(color: colors.onSurface),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GameModeTile extends StatelessWidget {
  final bool sandbox, multiplayer;
  final bool showPlayers;
  final String label;
  final String? subtitle, packName;
  final PackItem<GameMode>? mode;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final bool? selected;

  const GameModeTile({
    super.key,
    this.sandbox = false,
    this.multiplayer = false,
    this.showPlayers = false,
    required this.label,
    this.subtitle,
    this.packName,
    this.selected,
    this.onPlay,
    required this.mode,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final players = showPlayers ? mode?.item.players : null;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final caption = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        Text(
          label,
          maxLines: showPlayers ? null : 1,
          overflow: showPlayers ? null : TextOverflow.ellipsis,
          style: showPlayers ? text.titleMedium : text.titleLarge,
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            maxLines: showPlayers ? null : 1,
            overflow: showPlayers ? null : TextOverflow.ellipsis,
            style: text.bodySmall,
          ),
        if (packName != null)
          Text(
            packName!,
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );
    return Semantics(
      selected: selected,
      child: Card.filled(
        margin: showPlayers ? EdgeInsets.zero : null,
        color: selected == true ? colors.secondaryContainer : null,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showPlayers)
                Stack(
                  fit: StackFit.passthrough,
                  children: [
                    GameModeThumbnail(
                      mode: mode,
                      sandbox: sandbox,
                      multiplayer: multiplayer,
                    ),
                    PositionedDirectional(
                      start: 2,
                      top: 2,
                      child: IconButton.filled(
                        tooltip: AppLocalizations.of(context).playMode(label),
                        onPressed: onPlay,
                        icon: const Icon(PhosphorIconsFill.play, size: 20),
                      ),
                    ),
                    if (players != null)
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Align(
                            alignment: AlignmentDirectional.topEnd,
                            child: GameModePlayerCount(players: players),
                          ),
                        ),
                      ),
                  ],
                )
              else
                Flexible(
                  child: GameModeThumbnail(
                    mode: mode,
                    sandbox: sandbox,
                    multiplayer: multiplayer,
                  ),
                ),
              Padding(
                padding: showPlayers
                    ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                    : const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: caption,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
