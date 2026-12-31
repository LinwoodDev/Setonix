import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/api/open.dart';
import 'package:swamp_api/swamp_api.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix/widgets/search.dart';
import 'package:setonix_api/setonix_api.dart';

void _connect(
  BuildContext context,
  String address,
  bool secure, {
  bool pop = true,
}) {
  if (pop) Navigator.of(context).pop();
  GoRouter.of(context).goNamed(
    'connect',
    queryParameters: {'address': address, 'secure': secure.toString()},
  );
}

class ConnectEditDialog extends StatefulWidget {
  final ListGameServer? initialValue;
  final int? index;

  const ConnectEditDialog({super.key, this.initialValue, this.index});

  @override
  State<ConnectEditDialog> createState() => _ConnectEditDialogState();
}

class _ConnectEditDialogState extends State<ConnectEditDialog> {
  late String _address = widget.initialValue?.address ?? '';
  late String _name = widget.initialValue?.name ?? '';
  late bool _secure = widget.initialValue?.secure ?? true;
  late bool _highlighted = widget.initialValue?.highlighted ?? true;
  final _addressField = GlobalKey<FormFieldState<String>>();

  Uri? get _server {
    if (_address.trim().isEmpty) return null;
    try {
      return gameServerAddress(_address, _secure);
    } on FormatException {
      return null;
    }
  }

  String? _validateAddress(String? value) {
    if (value == null || value.trim().isEmpty) {
      return LeapLocalizations.of(context).shouldNotEmpty;
    }
    final loc = AppLocalizations.of(context);
    final uri = _server;
    if (uri == null || uri.host.contains('%')) return loc.invalidServerAddress;
    if (isSwampAddress(uri)) {
      try {
        decodeSwampInvite(uri);
      } on FormatException {
        return loc.invalidSwampInvite;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final uri = _server;
    final isSwamp = uri != null && isSwampAddress(uri);
    // Swamp invitations already specify the relay's transport.
    final secure = isSwamp ? uri.isScheme('swamp+wss') : _secure;

    void connect() {
      if (!_addressField.currentState!.validate()) return;
      _connect(context, _address.trim(), secure);
    }

    return ResponsiveAlertDialog(
      title: Text(AppLocalizations.of(context).connect),
      leading: IconButton.outlined(
        icon: const Icon(PhosphorIconsLight.x),
        onPressed: () => Navigator.of(context).pop(),
      ),
      constraints: const BoxConstraints(maxWidth: LeapBreakpoints.compact),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(PhosphorIconsLight.shieldCheck),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  AppLocalizations.of(context).connectTrustDescription,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (widget.index != null) ...[
            TextFormField(
              initialValue: _name,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).name,
                filled: true,
              ),
              onChanged: (value) => _name = value,
            ),
            const SizedBox(height: 8),
          ],
          TextFormField(
            key: _addressField,
            initialValue: _address,
            onChanged: (value) => setState(() => _address = value),
            validator: _validateAddress,
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context).address,
              filled: true,
            ),
            onFieldSubmitted: widget.index == null ? (_) => connect() : null,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            title: Text(AppLocalizations.of(context).highlighted),
            value: _highlighted,
            onChanged: (value) => setState(() => _highlighted = value),
          ),
          if (isSwamp || !kIsWeb || Uri.base.isScheme('http'))
            SwitchListTile(
              title: Text(AppLocalizations.of(context).secure),
              value: secure,
              onChanged: isSwamp
                  ? null
                  : (value) => setState(() => _secure = value),
            ),
        ],
      ),
      actions: [
        ElevatedButton.icon(
          onPressed: () {
            if (!_addressField.currentState!.validate()) return;
            final cubit = context.read<SettingsCubit>();
            var updated = widget.initialValue ?? ListGameServer(address: '');
            updated = updated.copyWith(
              address: _address.trim(),
              secure: secure,
              name: _name,
              highlighted: _highlighted,
            );
            if (widget.index case final index?) {
              cubit.updateServer(index, updated);
            } else {
              cubit.addServer(updated);
            }
            Navigator.of(context).pop();
          },
          label: Text(AppLocalizations.of(context).save),
          icon: const Icon(PhosphorIconsLight.floppyDisk),
        ),
        if (widget.index == null)
          FilledButton.icon(
            onPressed: connect,
            label: Text(AppLocalizations.of(context).connect),
            icon: const Icon(PhosphorIconsLight.link),
          ),
      ],
    );
  }
}

class ServersDialog extends StatelessWidget {
  const ServersDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveAlertDialog(
      title: Text(AppLocalizations.of(context).multiplayer),
      leading: IconButton.outlined(
        icon: const Icon(PhosphorIconsLight.x),
        onPressed: () => Navigator.of(context).pop(),
      ),
      constraints: const BoxConstraints(
        maxWidth: LeapBreakpoints.expanded,
        maxHeight: 700,
      ),
      content: const ServersView(popOnConnect: true),
    );
  }
}

class ServersView extends StatefulWidget {
  final bool popOnConnect;

  const ServersView({super.key, this.popOnConnect = false});

  @override
  State<ServersView> createState() => _ServersViewState();
}

class _ServersViewState extends State<ServersView> {
  Stream<Map<GameServer, GameProperty?>>? _servers;
  final Map<GameServer, Future<Uint8List?>> _thumbnails = {};

  bool _isMobileOpen = false;
  GameServer? _selected;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _buildServersStream();
  }

  void _buildServersStream([SetonixSettings? settings]) {
    settings ??= context.read<SettingsCubit>().state;
    _servers = context.read<NetworkService>().fetchServersWithProperties(
      browsable: settings.showConnectBrowse,
      local: settings.showConnectYour,
    );
  }

  void _refreshServers(SetonixSettings settings) {
    setState(() {
      _thumbnails.clear();
      _buildServersStream(settings);
    });
  }

  Widget _buildTitle(BuildContext context, GameServer server) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          server.display,
          style: Theme.of(context).textTheme.titleLarge,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (server is ListGameServer && server.name.isNotEmpty)
          Text(
            server.address,
            style: Theme.of(context).textTheme.titleMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }

  Widget _buildThumbnail(
    GameServer server,
    GameProperty? property, {
    double size = 48,
  }) {
    Widget fallback() => SizedBox.square(
      dimension: size,
      child: const Icon(PhosphorIconsLight.puzzlePiece),
    );
    if (!_hasThumbnail(server, property)) return fallback();
    final thumbnail = _thumbnails.putIfAbsent(
      server,
      () => context.read<NetworkService>().fetchThumbnail(server),
    );
    return FutureBuilder(
      future: thumbnail,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return fallback();
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(
            data,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => fallback(),
          ),
        );
      },
    );
  }

  bool _hasThumbnail(GameServer server, GameProperty? property) =>
      server is ListGameServer && server.thumbnail.isNotEmpty ||
      property?.hasThumbnail == true;

  Widget _buildLeading(
    BuildContext context,
    GameServer server,
    GameProperty? property,
    bool highlighted,
  ) {
    if (_hasThumbnail(server, property)) {
      return _buildThumbnail(server, property);
    }
    final primaryColor = ColorScheme.of(context).primary;
    final defaultColor = IconTheme.of(context).color;
    return switch (server) {
      LanGameServer() => const Icon(PhosphorIconsLight.mapPin),
      BrowsedGameServer() => Icon(
        PhosphorIcons.globe(
          highlighted ? PhosphorIconsStyle.fill : PhosphorIconsStyle.light,
        ),
        color: highlighted ? primaryColor : defaultColor,
      ),
      ListGameServer() => Icon(
        PhosphorIcons.puzzlePiece(
          highlighted ? PhosphorIconsStyle.fill : PhosphorIconsStyle.light,
        ),
        color: highlighted ? primaryColor : defaultColor,
      ),
    };
  }

  Widget _buildDetails(
    BuildContext context,
    bool secure,
    GameProperty property,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Chip(
          avatar: Icon(
            secure
                ? PhosphorIconsLight.shieldCheck
                : PhosphorIconsLight.shieldSlash,
          ),
          label: Text(secure ? 'Secure' : 'Not secure'),
        ),
        Chip(
          avatar: const Icon(PhosphorIconsLight.users),
          label: Text(
            '${property.currentPlayers}/${property.maxPlayers ?? '?'} players',
          ),
        ),
      ],
    );
  }

  List<Widget> _buildDetailsChildren(GameProperty server) => [
    ListTile(
      leading: const Icon(PhosphorIconsLight.textAlignLeft),
      title: Text(AppLocalizations.of(context).description),
      subtitle: Text(
        server.description.isEmpty
            ? AppLocalizations.of(context).noServerDescription
            : server.description,
      ),
    ),
  ];
  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SettingsCubit, SetonixSettings>(
      listenWhen: (previous, current) =>
          previous.serverList != current.serverList ||
          previous.showConnectYour != current.showConnectYour ||
          previous.showConnectBrowse != current.showConnectBrowse,
      buildWhen: (previous, current) =>
          previous.servers != current.servers ||
          previous.showConnectYour != current.showConnectYour ||
          previous.showConnectBrowse != current.showConnectBrowse,
      listener: (context, state) => _refreshServers(state),
      builder: (context, settings) =>
          StreamBuilder<Map<GameServer, GameProperty?>>(
            stream: _servers,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Column(
                    children: [
                      Text(
                        AppLocalizations.of(context).error,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(snapshot.error.toString()),
                    ],
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final allServers = snapshot.data!;
              final servers = allServers.entries
                  .where(
                    (server) => server.key.display.toLowerCase().contains(
                      _search.toLowerCase(),
                    ),
                  )
                  .toList();
              final isMobile =
                  MediaQuery.sizeOf(context).width < LeapBreakpoints.medium;
              final property = allServers.containsKey(_selected)
                  ? (allServers[_selected] ?? const GameProperty())
                  : null;
              final server = _selected ?? ListGameServer(address: '');
              Widget buildPlayButton(GameServer target) {
                final savedIndex = target is ListGameServer
                    ? settings.servers.indexOf(target)
                    : -1;
                return SizedBox(
                  height: 48,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(PhosphorIconsLight.play),
                          label: Text(AppLocalizations.of(context).play),
                          onPressed: () => _connect(
                            context,
                            target.address,
                            target.secure,
                            pop: widget.popOnConnect,
                          ),
                        ),
                      ),
                      if (target is ListGameServer && savedIndex >= 0) ...[
                        const SizedBox(width: 8),
                        Row(
                          children: [
                            IconButton.outlined(
                              icon: const Icon(PhosphorIconsLight.pencil),
                              tooltip: AppLocalizations.of(context).edit,
                              onPressed: () {
                                showDialog<bool>(
                                  context: context,
                                  builder: (context) => ConnectEditDialog(
                                    initialValue: target,
                                    index: savedIndex,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 8),
                            IconButton.outlined(
                              icon: const Icon(PhosphorIconsLight.trash),
                              tooltip: AppLocalizations.of(context).delete,
                              onPressed: () => showDialog(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: Text(
                                    AppLocalizations.of(context).deleteServer,
                                  ),
                                  content: Text(
                                    AppLocalizations.of(context)
                                        .deleteServerMessage,
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(context).pop(),
                                      child: Text(
                                        AppLocalizations.of(context).cancel,
                                      ),
                                    ),
                                    ElevatedButton(
                                      onPressed: () {
                                        final cubit = context
                                            .read<SettingsCubit>();
                                        final index = cubit.state.servers
                                            .indexOf(target);
                                        if (index >= 0) {
                                          cubit.removeServer(index);
                                        }
                                        Navigator.of(context).pop();
                                        if (_isMobileOpen) {
                                          Navigator.of(context).pop();
                                        }
                                        setState(() => _selected = null);
                                      },
                                      child: Text(
                                        AppLocalizations.of(context).delete,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              }

              final listView = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: servers.isEmpty
                        ? _FriendlyInfoState(
                            icon: PhosphorIconsLight.plugsConnected,
                            title: AppLocalizations.of(context).noServers,
                            message: AppLocalizations.of(context)
                                .noServersDescription,
                          )
                        : ListView.builder(
                            itemCount: servers.length,
                            itemBuilder: (context, index) {
                              final entry = servers[index];
                              final current = entry.key;
                              final highlighted =
                                  current is ListGameServer &&
                                  current.highlighted;
                              final highlightColor = highlighted
                                  ? ColorScheme.of(context).primary
                                        .withValues(alpha: 0.08)
                                  : null;
                              return ListTile(
                                tileColor: highlightColor,
                                selectedTileColor: highlightColor,
                                title: Text(
                                  current.display,
                                  style: TextStyle(
                                    fontWeight: highlighted
                                        ? FontWeight.w800
                                        : FontWeight.normal,
                                  ),
                                ),
                                subtitle: Text(switch (current) {
                                  LanGameServer() => AppLocalizations.of(
                                    context,
                                  ).lanServerDescription,
                                  BrowsedGameServer() => AppLocalizations.of(
                                    context,
                                  ).browsedServerDescription,
                                  ListGameServer() => current.address,
                                }),
                                leading: _buildLeading(
                                  context,
                                  current,
                                  entry.value,
                                  highlighted,
                                ),
                                onTap: () {
                                  setState(() {
                                    _selected = current;
                                    _isMobileOpen = isMobile;
                                  });
                                  if (isMobile) {
                                    showLeapBottomSheet(
                                      context: context,
                                      titleBuilder: (context) =>
                                          _buildTitle(context, current),
                                      actionsBuilder: (context) => [
                                        if (_hasThumbnail(
                                          current,
                                          entry.value,
                                        )) ...[
                                          _buildThumbnail(
                                            current,
                                            entry.value,
                                            size: 64,
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        if (entry.value != null) ...[
                                          _buildDetails(
                                            context,
                                            current.secure,
                                            entry.value ?? const GameProperty(),
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                      ],
                                      childrenBuilder: (context) => [
                                        ..._buildDetailsChildren(
                                          entry.value ?? const GameProperty(),
                                        ),
                                        const SizedBox(height: 16),
                                        Padding(
                                          padding: const EdgeInsets.all(8.0),
                                          child: buildPlayButton(current),
                                        ),
                                      ],
                                    ).then((_) {
                                      if (mounted) {
                                        setState(() => _isMobileOpen = false);
                                      }
                                    });
                                  }
                                },
                                selected:
                                    server == current &&
                                    (!isMobile || _isMobileOpen),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      icon: const Icon(PhosphorIconsLight.plus),
                      label: Text(LeapLocalizations.of(context).create),
                      onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (context) => const ConnectEditDialog(),
                      ),
                    ),
                  ),
                ],
              );
              return Column(
                children: [
                  RowSearchView(
                    onSearchChanged: (value) => setState(() {
                      _search = value;
                    }),
                    children: [
                      InputChip(
                        label: Text(AppLocalizations.of(context).yourServers),
                        avatar: const Icon(PhosphorIconsLight.puzzlePiece),
                        showCheckmark: false,
                        selected: settings.showConnectYour,
                        onPressed: () => context
                            .read<SettingsCubit>()
                            .changeShowConnectYour(!settings.showConnectYour),
                      ),
                      InputChip(
                        label: Text(AppLocalizations.of(context).browse),
                        avatar: const Icon(PhosphorIconsLight.globe),
                        showCheckmark: false,
                        selected: settings.showConnectBrowse,
                        onPressed: () => context
                            .read<SettingsCubit>()
                            .changeShowConnectBrowse(
                              !settings.showConnectBrowse,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(child: listView),
                        if (!isMobile) ...[
                          const VerticalDivider(),
                          Expanded(
                            child: property == null
                                ? _FriendlyInfoState(
                                    icon: PhosphorIconsLight.handTap,
                                    title: AppLocalizations.of(context)
                                        .selectServer,
                                    message: AppLocalizations.of(context)
                                        .selectServerDescription,
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.all(8.0),
                                        child: DefaultTextStyle(
                                          style:
                                              Theme.of(context)
                                                  .textTheme
                                                  .titleLarge ??
                                              const TextStyle(),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (_hasThumbnail(
                                                server,
                                                property,
                                              )) ...[
                                                _buildThumbnail(
                                                  server,
                                                  property,
                                                  size: 72,
                                                ),
                                                const SizedBox(width: 12),
                                              ],
                                              Expanded(
                                                child: _buildTitle(
                                                  context,
                                                  server,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              _buildDetails(
                                                context,
                                                server.secure,
                                                property,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: ListView(
                                          children: _buildDetailsChildren(
                                            property,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      buildPlayButton(server),
                                    ],
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }
}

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
