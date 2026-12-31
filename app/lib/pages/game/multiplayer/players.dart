import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';

class GamePlayersOverlay extends StatelessWidget {
  final VoidCallback onClose, onMultiplayer;

  const GamePlayersOverlay({
    super.key,
    required this.onClose,
    required this.onMultiplayer,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final id = context.select((WorldBloc bloc) => bloc.state.id);
    final online = context.select(
      (WorldBloc bloc) => bloc.state.world.serverState.players,
    );
    // Keep the local player first, including during solo play.
    final players = <int, String?>{
      id: null,
      for (final player in online) player.id: player.name,
    }.entries.toList(growable: false);
    return SafeArea(
      minimum: const EdgeInsets.all(12),
      child: Align(
        alignment: AlignmentDirectional.topEnd,
        child: Material(
          elevation: 4,
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 268, maxHeight: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${l10n.players} (${players.length})',
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.close,
                        icon: const PhosphorIcon(PhosphorIconsLight.x),
                        onPressed: onClose,
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    primary: false,
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: players.length,
                    itemBuilder: (context, index) {
                      final player = players[index];
                      final name = player.value?.trim();
                      final mine = player.key == id;
                      return ListTile(
                        dense: true,
                        leading: PhosphorIcon(
                          mine
                              ? PhosphorIconsFill.user
                              : PhosphorIconsLight.user,
                          color: mine ? theme.colorScheme.primary : null,
                        ),
                        title: Text(
                          name == null || name.isEmpty
                              ? l10n.defaultPlayerName(player.key)
                              : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: mine
                            ? Text(l10n.you, style: theme.textTheme.labelMedium)
                            : null,
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                TextButton.icon(
                  onPressed: onMultiplayer,
                  icon: const PhosphorIcon(PhosphorIconsLight.gearSix),
                  label: Text(l10n.multiplayer),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
