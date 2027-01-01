import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/helpers/game_mode.dart';
import 'package:setonix/pages/home/create.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix/widgets/game_mode.dart';
import 'package:setonix_api/setonix_api.dart';

class RecentHomeView extends StatefulWidget {
  const RecentHomeView({super.key});

  @override
  State<RecentHomeView> createState() => _RecentHomeViewState();
}

class _RecentHomeViewState extends State<RecentHomeView> {
  Future<List<_RecentGameDetails>>? _detailsFuture;
  List<RecentGameEntry>? _recentGames;

  void _updateDetailsFuture(List<RecentGameEntry> recentGames) {
    if (_recentGames == recentGames) return;
    _recentGames = recentGames;
    _detailsFuture = recentGames.isEmpty ? null : _loadDetails(recentGames);
  }

  Future<List<_RecentGameDetails>> _loadDetails(
    List<RecentGameEntry> recentGames,
  ) async {
    final fileSystem = context.read<SetonixFileSystem>();
    final packs = await fileSystem.getPacks();
    final packsByNamespace = <String, SetonixData>{};
    for (final file in packs) {
      final pack = file.load();
      packsByNamespace[file.identifier] = pack;
    }

    await fileSystem.worldSystem.initialize();
    final worlds = await fileSystem.worldSystem.getFiles();
    return Future.wait(
      recentGames.map((entry) async {
        SetonixData? data;
        if (!entry.isMultiplayer) {
          data = _findRecentWorld(worlds, entry);
        }
        final modeLocation = data?.getInfoOrDefault().gameMode;
        final modePack = packsByNamespace[modeLocation?.namespace];
        return _RecentGameDetails(
          entry: entry,
          name: data?.getMetadata()?.name.trim(),
          mode: modeLocation == null
              ? null
              : modePack?.getModeItem(modeLocation.id, modeLocation.namespace),
        );
      }),
    );
  }

  SetonixData? _findRecentWorld(
    List<FileSystemFile<SetonixData>> worlds,
    RecentGameEntry entry,
  ) {
    final path = _recentPath(entry.location);
    final key = AssetLocation(path: entry.name).pathWithoutLeadingSlash;
    for (final world in worlds) {
      if (world.pathWithoutLeadingSlash == key ||
          world.fileNameWithoutExtension == key ||
          world.fileName == key ||
          world.pathWithoutLeadingSlash == path ||
          world.fileName == path ||
          world.fileNameWithoutExtension == path) {
        return world.data;
      }
    }
    for (final world in worlds) {
      final metadata = world.data?.getMetadata();
      if (metadata?.name == entry.name) return world.data;
    }
    return null;
  }

  String _recentPath(Uri location) {
    if (!location.isScheme('file')) return location.toString();
    try {
      return location.toFilePath();
    } catch (_) {
      return location.pathSegments.isEmpty
          ? location.path
          : location.pathSegments.last;
    }
  }

  void _openRecent(BuildContext context, RecentGameEntry entry) {
    final router = GoRouter.of(context);
    if (entry.isMultiplayer) {
      final address = entry.location;
      final secure = !address.isScheme('ws') && !address.isScheme('http');
      router.goNamed(
        'connect',
        queryParameters: {
          'address': address.toString(),
          'secure': secure.toString(),
        },
      );
      return;
    }
    router.goNamed(
      'game',
      pathParameters: {
        'name': AssetLocation(path: entry.name).pathWithoutLeadingSlash,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: BlocBuilder<SettingsCubit, SetonixSettings>(
          buildWhen: (previous, current) =>
              previous.recentGames != current.recentGames,
          builder: (context, state) {
            _updateDetailsFuture(state.recentGames);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: 12,
                  overflowSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(PhosphorIconsLight.clockCounterClockwise),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            AppLocalizations.of(context).recentGames,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      onPressed: () => context.go('/games'),
                      tooltip: AppLocalizations.of(context).games,
                      icon: const Icon(PhosphorIconsLight.folderOpen),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 36),
                  child: Text(
                    state.recentGames.isEmpty
                        ? AppLocalizations.of(context).noRecentGamesDescription
                        : AppLocalizations.of(context).recentGamesDescription,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 16),
                if (state.recentGames.isEmpty)
                  const SandboxStartTile()
                else
                  FutureBuilder<List<_RecentGameDetails>>(
                    future: _detailsFuture,
                    builder: (context, snapshot) {
                      final details =
                          snapshot.data ??
                          state.recentGames
                              .map((entry) => _RecentGameDetails(entry: entry))
                              .toList();
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          return GridView.builder(
                            itemCount: details.length,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 350,
                                  mainAxisSpacing: 4,
                                  crossAxisSpacing: 4,
                                  childAspectRatio: 9 / 8,
                                ),
                            itemBuilder: (context, index) {
                              final game = details[index];
                              final multiplayer = game.entry.isMultiplayer;
                              final label = game.label;
                              final subtitle = multiplayer
                                  ? AppLocalizations.of(context).multiplayer
                                  : getGameModeLabel(context, game.mode);
                              return GameModeTile(
                                key: ValueKey(game.entry.location),
                                label: label,
                                subtitle:
                                    gameModeNameSuffix(label, subtitle) == null
                                    ? subtitle
                                    : null,
                                mode: game.mode,
                                multiplayer: multiplayer,
                                sandbox: game.mode == null,
                                onTap: () => _openRecent(context, game.entry),
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RecentGameDetails {
  final RecentGameEntry entry;
  final String? name;
  final PackItem<GameMode>? mode;

  const _RecentGameDetails({required this.entry, this.name, this.mode});

  String get label {
    if (entry.isMultiplayer) return entry.name;
    if (name != null && name!.isNotEmpty) return name!;
    return AssetLocation(path: entry.name).pathWithoutLeadingSlash;
  }
}
