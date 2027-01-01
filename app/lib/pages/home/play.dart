import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:rxdart/rxdart.dart';
import 'package:setonix/api/open.dart';
import 'package:setonix/api/save.dart';
import 'package:setonix/helpers/game_mode.dart';
import 'package:setonix/pages/home/create.dart';
import 'package:setonix/pages/home/quick_game.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix/widgets/game_mode.dart';
import 'package:setonix_api/setonix_api.dart';

class PlayDialog extends StatelessWidget {
  const PlayDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveAlertDialog(
      title: Text(AppLocalizations.of(context).singleplayer),
      leading: IconButton.outlined(
        icon: const Icon(PhosphorIconsLight.x),
        onPressed: () => Navigator.of(context).pop(),
      ),
      constraints: const BoxConstraints(
        maxWidth: LeapBreakpoints.expanded,
        maxHeight: 700,
      ),
      content: const PlayView(),
    );
  }
}

class PlayView extends StatefulWidget {
  const PlayView({super.key});

  @override
  State<PlayView> createState() => _PlayViewState();
}

class _PlayViewState extends State<PlayView> {
  late final TypedKeyFileSystem<SetonixData> _worldSystem;
  late final SetonixFileSystem _fileSystem;
  late Stream<List<FileSystemFile<SetonixData>>> _gamesStream;
  late Future<List<PackItem<GameMode>>> _modesFuture;
  _GameModeChoice? _selectedMode;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _fileSystem = context.read<SetonixFileSystem>();
    _worldSystem = _fileSystem.worldSystem;
    _gamesStream = ValueConnectableStream(_fetchGames()).autoConnect();
    _modesFuture = _loadGameModes();
  }

  Stream<List<FileSystemFile<SetonixData>>> _fetchGames() async* {
    await _worldSystem.initialize();
    yield* _worldSystem.fetchFiles();
  }

  void _reloadGames() {
    if (!mounted) return;
    setState(() {
      _gamesStream = ValueConnectableStream(_fetchGames()).autoConnect();
    });
  }

  Future<List<PackItem<GameMode>>> _loadGameModes() async {
    final modes = <PackItem<GameMode>>[];
    for (final file in await _fileSystem.getPacks()) {
      final data = file.load();
      for (final id in data.getModes()) {
        final mode = data.getModeItem(id, file.identifier);
        if (mode != null) modes.add(mode);
      }
    }
    return modes;
  }

  bool _matchesMode(FileSystemFile<SetonixData> game) {
    final gameMode = game.data?.getInfoOrDefault().gameMode;
    final selectedMode = _selectedMode?.mode;
    if (selectedMode == null) return gameMode == null;
    return gameMode?.toString() == selectedMode.location.toString();
  }

  void _play(FileSystemFile<SetonixData> game) {
    GoRouter.of(
      context,
    ).goNamed('game', pathParameters: {'name': game.pathWithoutLeadingSlash});
  }

  Future<void> _quickPlay(PackItem<GameMode>? mode) async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      await startQuickGame(context, mode);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _createGame({bool full = false}) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => full
          ? const CreateDialog()
          : CreateDialog(
              initialModeTemplate: _selectedMode?.mode,
              lockedModeSelection: true,
              customOnly: _selectedMode?.mode == null,
            ),
    );
    if (result ?? false) _reloadGames();
  }

  Future<void> _deleteGame(FileSystemFile<SetonixData> game) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).deleteGame),
        content: Text(AppLocalizations.of(context).deleteGameMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context).delete),
          ),
        ],
      ),
    );
    if (!(result ?? false)) return;
    await _worldSystem.deleteFile(game.path);
    _reloadGames();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PackItem<GameMode>>>(
      future: _modesFuture,
      builder: (context, modesSnapshot) {
        final modes = modesSnapshot.data;
        if (modes == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final selected = _selectedMode;
        final choices = gameModeChoices(context, modes);
        return AbsorbPointer(
          absorbing: _starting,
          child: GameModeSearch(
            modeCount: choices.length,
            playerFilters: modes.any((mode) => mode.item.players != null),
            builder: (filters) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: selected == null
                  ? _ModePickerView(
                      key: const PageStorageKey('modes'),
                      choices: choices,
                      filters: filters,
                      onQuickPlay: _quickPlay,
                      onCreate: () => _createGame(full: true),
                      onSelected: (choice) => setState(() {
                        _selectedMode = choice;
                      }),
                    )
                  : _ModeGamesView(
                      key: ValueKey(selected.mode?.location.toString() ?? ''),
                      choice: selected,
                      gamesStream: _gamesStream,
                      matchesMode: _matchesMode,
                      onBack: () => setState(() => _selectedMode = null),
                      onCreate: _createGame,
                      onQuickPlay: () => _quickPlay(selected.mode),
                      onImport: () => importFile(
                        context,
                        _fileSystem,
                      ).then((_) => _reloadGames()),
                      onPlay: _play,
                      onDelete: _deleteGame,
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _GameScrollView extends StatelessWidget {
  final List<Widget> slivers;

  const _GameScrollView({required this.slivers});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final margin = math.max(0.0, (constraints.maxWidth - 1200) / 2);
      return CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: margin + 16,
              vertical: 16,
            ),
            sliver: SliverMainAxisGroup(slivers: slivers),
          ),
        ],
      );
    },
  );
}

class _ModePickerView extends StatelessWidget {
  final List<_GameModeChoice> choices;
  final GameModeFilters filters;
  final VoidCallback onCreate;
  final ValueChanged<PackItem<GameMode>?> onQuickPlay;
  final ValueChanged<_GameModeChoice> onSelected;

  const _ModePickerView({
    super.key,
    required this.choices,
    required this.filters,
    required this.onQuickPlay,
    required this.onCreate,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final sandbox = (
      mode: null,
      label: AppLocalizations.of(context).sandbox,
      description: null,
    );
    final controls = filters.controls;
    final visible = [
      if (controls != null && filters.matches(sandbox.label)) sandbox,
      for (final choice in choices)
        if (filters.matches(
          choice.label,
          choice.description,
          choice.mode?.item.players,
        ))
          choice,
      if (controls == null) sandbox,
    ];
    return _GameScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _CatalogHeader(choices: choices, onCreate: onCreate),
          ),
        ),
        if (controls != null) SliverToBoxAdapter(child: controls),
        if (visible.isEmpty)
          SliverToBoxAdapter(child: filters.empty(context))
        else
          GameModeGrid(
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final choice = visible[index];
              return GameModeTile(
                key: ValueKey(choice.mode?.location.toString()),
                sandbox: choice.mode == null,
                showPlayers: true,
                label: choice.label,
                subtitle: choice.description,
                mode: choice.mode,
                onTap: () => onSelected(choice),
                onPlay: () => onQuickPlay(choice.mode),
              );
            },
          ),
      ],
    );
  }
}

class _ModeGamesView extends StatelessWidget {
  final _GameModeChoice choice;
  final Stream<List<FileSystemFile<SetonixData>>> gamesStream;
  final bool Function(FileSystemFile<SetonixData> game) matchesMode;
  final VoidCallback onBack;
  final VoidCallback onCreate;
  final VoidCallback onQuickPlay;
  final VoidCallback onImport;
  final ValueChanged<FileSystemFile<SetonixData>> onPlay;
  final ValueChanged<FileSystemFile<SetonixData>> onDelete;

  const _ModeGamesView({
    super.key,
    required this.choice,
    required this.gamesStream,
    required this.matchesMode,
    required this.onBack,
    required this.onCreate,
    required this.onQuickPlay,
    required this.onImport,
    required this.onPlay,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FileSystemFile<SetonixData>>>(
      stream: gamesStream,
      builder: (context, snapshot) {
        final games = snapshot.data?.where(matchesMode).toList();
        if (games == null) {
          return const Center(child: CircularProgressIndicator());
        }
        games.sort((a, b) {
          final aMetadata = a.data?.getMetadata() ?? const FileMetadata();
          final bMetadata = b.data?.getMetadata() ?? const FileMetadata();
          final aName = aMetadata.name.isEmpty
              ? a.pathWithoutLeadingSlash
              : aMetadata.name;
          final bName = bMetadata.name.isEmpty
              ? b.pathWithoutLeadingSlash
              : bMetadata.name;
          return aName.compareTo(bName);
        });
        return _GameScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: _GameHeader(
                choice: choice,
                onBack: onBack,
                onPlay: onQuickPlay,
                onCreate: onCreate,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(4, 20, 0, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          AppLocalizations.of(context).savedGames,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton.outlined(
                      onPressed: onImport,
                      tooltip: AppLocalizations.of(context).import,
                      icon: const Icon(PhosphorIconsLight.arrowSquareIn),
                    ),
                  ],
                ),
              ),
            ),
            if (games.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _FriendlyInfoState(
                  icon: PhosphorIconsLight.cards,
                  title: AppLocalizations.of(context).noSavedGames,
                  message: AppLocalizations.of(context).autoSaveHint,
                ),
              )
            else
              SliverList.separated(
                itemCount: games.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final game = games[index];
                  return _GameTile(
                    key: ValueKey(game.path),
                    game: game,
                    modeLabel: choice.label,
                    onPlay: () => onPlay(game),
                    onExport: () =>
                        exportData(context, game.data!, game.fileName),
                    onDelete: () => onDelete(game),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _CatalogHeader extends StatelessWidget {
  final List<_GameModeChoice> choices;
  final VoidCallback onCreate;

  const _CatalogHeader({required this.choices, required this.onCreate});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final previews = choices
        .map((choice) => choice.mode)
        .nonNulls
        .where((mode) => mode.item.preview?.isNotEmpty == true)
        .take(3)
        .toList();
    final help = Text(loc.savedGamesDescription, style: text.bodyMedium);
    final create = OutlinedButton.icon(
      onPressed: onCreate,
      icon: const Icon(PhosphorIconsLight.plus),
      label: Text(LeapLocalizations.of(context).create),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final compact = constraints.maxWidth < 650 * scale;
        final separate = constraints.maxWidth < 350 * scale;
        final title = Semantics(
          header: true,
          child: Text(
            loc.selectGame,
            style: !separate && constraints.maxWidth < 400 * scale
                ? text.titleLarge?.copyWith(fontSize: 19)
                : compact
                ? text.titleLarge
                : text.headlineSmall,
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: compact ? 12 : 20,
              children: [
                if (previews.isNotEmpty)
                  SizedBox(
                    width: compact ? 68 : 130,
                    child: _PreviewFan(modes: previews),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [title, if (!compact) help],
                  ),
                ),
                if (!separate) create,
              ],
            ),
            if (compact) help,
            if (separate)
              Align(alignment: AlignmentDirectional.centerStart, child: create),
          ],
        );
      },
    );
  }
}

/// Decorative samples from the installed packs. Filtering the grid keeps
/// the same artwork and never changes the scroll offset of the first row.
class _PreviewFan extends StatelessWidget {
  final List<PackItem<GameMode>> modes;

  const _PreviewFan({required this.modes});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 1.65,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final (i, mode) in modes.indexed)
              Align(
                alignment: Alignment(
                  modes.length == 1 ? 0 : (i / (modes.length - 1) - 0.5) * 1.6,
                  (i - 1) * 0.48,
                ),
                child: Transform.rotate(
                  angle: (i - (modes.length - 1) / 2) * 0.16,
                  child: FractionallySizedBox(
                    widthFactor: 0.67,
                    child: Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(8),
                      clipBehavior: Clip.antiAlias,
                      child: GameModeThumbnail(mode: mode, fit: BoxFit.cover),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GameHeader extends StatelessWidget {
  final _GameModeChoice choice;
  final VoidCallback onBack, onPlay, onCreate;

  const _GameHeader({
    required this.choice,
    required this.onBack,
    required this.onPlay,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    final mode = choice.mode;
    final description = mode == null
        ? loc.sandboxDescription
        : choice.description;
    final artwork = Stack(
      fit: StackFit.passthrough,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: GameModeThumbnail(mode: mode, sandbox: mode == null),
        ),
        PositionedDirectional(
          top: 4,
          start: 4,
          child: IconButton.filledTonal(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onBack,
            icon: const Icon(PhosphorIconsLight.arrowLeft),
          ),
        ),
      ],
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(choice.label, style: theme.textTheme.headlineMedium),
        ),
        if (description != null) ...[
          const SizedBox(height: 4),
          Text(description, style: theme.textTheme.bodyLarge),
        ],
        if (mode?.item.players case final players?) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GameModePlayerCount(players: players),
              if (players.recommended case final count?)
                Text(
                  loc.playerRecommendation(count),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            FilledButton.icon(
              onPressed: onPlay,
              icon: const Icon(PhosphorIconsFill.play),
              label: Text(loc.play),
            ),
            OutlinedButton.icon(
              onPressed: onCreate,
              icon: const Icon(PhosphorIconsLight.plus),
              label: Text(LeapLocalizations.of(context).create),
            ),
          ],
        ),
      ],
    );
    return Card.filled(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;
          if (compact) {
            return Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  artwork,
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      10,
                      14,
                      10,
                      8,
                    ),
                    child: details,
                  ),
                ],
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              spacing: 24,
              children: [
                SizedBox(
                  width: (constraints.maxWidth * 0.34).clamp(222.0, 340.0),
                  child: artwork,
                ),
                Expanded(child: details),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _GameTile extends StatelessWidget {
  final FileSystemFile<SetonixData> game;
  final String modeLabel;
  final VoidCallback onPlay, onExport, onDelete;

  const _GameTile({
    super.key,
    required this.game,
    required this.modeLabel,
    required this.onPlay,
    required this.onExport,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final metadata = game.data?.getMetadata() ?? const FileMetadata();
    final name = metadata.name.isEmpty
        ? game.pathWithoutLeadingSlash
        : metadata.name;
    final suffix = name == game.pathWithoutLeadingSlash
        ? gameModeNameSuffix(name, modeLabel)
        : null;
    final title = suffix == null
        ? name
        : '${AppLocalizations.of(context).quickGame}$suffix';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPlay,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                child: const Icon(PhosphorIconsLight.diceFive),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    if (metadata.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        metadata.description,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                    if (game.pathWithoutLeadingSlash != name) ...[
                      const SizedBox(height: 3),
                      Text(
                        game.pathWithoutLeadingSlash,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              MenuAnchor(
                builder: defaultMenuButton(),
                menuChildren: [
                  MenuItemButton(
                    leadingIcon: const Icon(PhosphorIconsLight.export),
                    onPressed: onExport,
                    child: Text(AppLocalizations.of(context).export),
                  ),
                  MenuItemButton(
                    leadingIcon: const Icon(PhosphorIconsLight.trash),
                    onPressed: onDelete,
                    child: Text(AppLocalizations.of(context).delete),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

typedef _GameModeChoice = ({
  PackItem<GameMode>? mode,
  String label,
  String? description,
});

class _FriendlyInfoState extends StatelessWidget {
  final IconData icon;
  final String title, message;

  const _FriendlyInfoState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
