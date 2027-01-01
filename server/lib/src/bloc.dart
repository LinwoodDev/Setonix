import 'dart:async';
import 'dart:io';

import 'package:bloc/bloc.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:consoler/consoler.dart';
import 'package:dart_leap/helpers.dart';
import 'package:path/path.dart' as p;
import 'package:setonix_server/setonix_server.dart';

const scriptSuffix = '.lua';

String _sanitizeWorldFileName(String worldName) {
  final name = p.basename(worldName);
  if (name.isEmpty || name == '.' || name == '..') {
    return defaultWorldName;
  }
  return name;
}

class WorldBloc extends Bloc<PlayableWorldEvent, WorldState>
    with ServerInterface {
  final SetonixServer server;
  final String worldName;
  late final PluginSystem _pluginSystem;
  late SetonixPlugin _serverPlugin;
  late final Map<String, String> _scriptStates;
  final _saves = CoalescedAsyncRunner(delay: Duration.zero);
  bool _saveNeedsScriptState = false;
  bool _collectingScriptState = false;

  PluginSystem get pluginSystem => _pluginSystem;

  ServerAssetManager get assetManager => server.assetManager;

  bool get autosave => server.configManager.autosave;

  EventSystem get eventSystem => _serverPlugin.eventSystem;

  WorldBloc(SetonixData data, this.server, this.worldName)
    : super(
        WorldState(
          data: data,
          table: data.getTableOrDefault(),
          metadata: data.getMetadataOrDefault(),
          info: data.getInfoOrDefault(),
        ),
      ) {
    _scriptStates = Map.from(state.data.getScriptStates());
    _pluginSystem = PluginSystem(server: this);
    on<ServerWorldEvent>((event, emit) async {
      final previous = state;
      final processed = processServerEvent(
        event,
        previous,
        signature: event is WorldInitialized
            ? assetManager.createSignature().values.toList()
            : const [],
      );
      final newState = processed.state;
      processed.responses.forEach(process);
      if (event is WorldInitialized) {
        server.log(
          "World initialized${(event.info?.gameMode != null) ? " with script ${event.info?.gameMode}" : ""}",
          level: LogLevel.info,
        );
        await _loadScripts((newState ?? state).info.gameMode);
      }
      if (newState == null) return;
      emit(newState);
      if (newState.needsSaveSince(previous)) unawaited(_saveAutomatically());
    }, transformer: sequential());
  }

  final _applying = Map<ServerWorldEvent, Completer<void>>.identity();

  Future<void> sendAndApply(ServerWorldEvent event, Channel target) async {
    if (target != kAnyChannel && target != kAuthorityChannel) {
      return sendEvent(event, target: target);
    }
    final applied = _applying[event] = Completer<void>();
    try {
      await sendEvent(event, target: target);
      await applied.future;
    } finally {
      _applying.remove(event)?.complete();
    }
  }

  @override
  void onDone(
    PlayableWorldEvent event, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    super.onDone(event, error, stackTrace);
    _applying.remove(event)?.complete();
  }

  @override
  void print(String message, [String? plugin]) {
    if (plugin != null && plugin.isNotEmpty) {
      server.log("[$plugin] $message", level: LogLevel.info);
    } else {
      server.log(message, level: LogLevel.info);
    }
  }

  Future<void> _loadScripts(ItemLocation? mode) async {
    await pluginSystem.closeAll();
    _serverPlugin = await _pluginSystem.registerPlugin('', SetonixPlugin.new);
    try {
      if (mode != null) {
        if (await pluginSystem.loadGameMode(assetManager, mode) == null) {
          server.log(
            'Failed to load game mode script: $mode',
            level: LogLevel.warning,
          );
        }
      }
    } catch (e) {
      server.log('Error loading script: $e', level: LogLevel.error);
    }

    final scriptsFolder = Directory(p.join(server.rootDirectory, 'scripts'));
    if (!await scriptsFolder.exists()) {
      await scriptsFolder.create(recursive: true);
    }
    final scriptFiles = (await scriptsFolder.list().toList())
        .whereType<File>()
        .where((file) => file.path.endsWith(scriptSuffix));
    server.log(
      "Found ${scriptFiles.length} script file(s)",
      level: LogLevel.info,
    );
    for (final file in scriptFiles) {
      try {
        final code = await file.readAsString();
        final relativePath = file.path.substring(
          scriptsFolder.path.length + 1,
          file.path.length - scriptSuffix.length,
        );
        await pluginSystem.registerLuauPlugin(relativePath, code);
      } catch (e) {
        server.log(
          'Error loading script from ${file.path}: $e',
          level: LogLevel.warning,
        );
      }
    }
  }

  Future<void> init() async {
    await _loadScripts(state.info.gameMode);
  }

  Future<void> resetWorld([ItemLocation? mode]) async {
    process(ModeChangeRequest(mode));
    await stream.first;
  }

  Future<void> save({bool force = false, bool collectScriptState = true}) {
    if (!force && !autosave) return Future<void>.value();

    // Collect script state if any request in this batch needs it.
    _saveNeedsScriptState |= collectScriptState;
    return _saves.schedule(_writeSave);
  }

  Future<void> _saveAutomatically({
    bool force = false,
    bool collectScriptState = true,
  }) async {
    try {
      await save(force: force, collectScriptState: collectScriptState);
    } catch (error) {
      server.log(
        'Failed to autosave world $worldName: $error',
        level: LogLevel.error,
      );
    }
  }

  Future<void> _writeSave() async {
    final collectScriptState = _saveNeedsScriptState;
    _saveNeedsScriptState = false;
    if (collectScriptState) {
      _collectingScriptState = true;
      try {
        await pluginSystem.collectState();
      } finally {
        _collectingScriptState = false;
      }
    }

    final safeWorldName = _sanitizeWorldFileName(worldName);
    final file = File(
      p.join(
        server.rootDirectory,
        SetonixServer.worldDirectory,
        '$safeWorldName${SetonixServer.worldSuffix}',
      ),
    );
    final bytes = state.save().setScriptStates(_scriptStates).exportAsBytes();
    final directory = await file.parent.create(recursive: true);
    // A unique staging directory keeps the write on the same filesystem and
    // prevents a partial save from being discovered as a world on startup.
    final staging = await directory.createTemp('.save-');
    try {
      final stagedFile = File(p.join(staging.path, p.basename(file.path)));
      await stagedFile.writeAsBytes(bytes, flush: true);
      await stagedFile.rename(file.path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException catch (error) {
        server.log(
          'Failed to clean up temporary world save: $error',
          level: LogLevel.warning,
        );
      }
    }
  }

  Future<void> onClientEvent(
    NetworkerPacket<WorldEvent> packet, {
    bool force = false,
  }) async {
    final data = packet.data;
    if (data is UserJoined || data is AuthenticateRequest) {
      // A reconnect can reuse a channel before Bloc clears its old roles.
      await Future.wait(_applying.values.map((c) => c.future));
    }
    if (!packet.isServer &&
        data is AuthenticateRequest &&
        !server.allowAuthenticationAttempt(packet.channel)) {
      server.log(
        'Authentication rate limit exceeded for channel ${packet.channel}.',
        level: LogLevel.warning,
      );
      server.kick(
        packet.channel,
        const KickMessage(reason: KickReason.challengeFailed),
      );
      return;
    }
    if (!packet.isServer &&
        data is ClientWorldEvent &&
        data is! AuthenticateRequest) {
      final user = server.userManager.getUser(packet.channel);
      if (user == null ||
          !canProcessClientEvent(
            user.roles,
            data,
            server.configManager.serverRoles,
          )) {
        server.log(
          'Rejected ${data.runtimeType} from channel ${packet.channel}: '
          '${user == null ? 'unauthenticated' : 'roles ${user.roles.join(', ')}'}',
          level: LogLevel.warning,
        );
        return;
      }
      if (!isValidClientEvent(
        data,
        packet.channel,
        state,
        assetManager: assetManager,
        allowManagementRequests: true,
      )) {
        server.log(
          'Rejected invalid ${data.runtimeType} payload from channel '
          '${packet.channel}.',
          level: LogLevel.warning,
        );
        return;
      }
      if (await _handleManagementEvent(data, packet.channel)) return;
    }
    ServerResponse? process;
    try {
      process = await processClientEvent(
        data is UserJoined ? null : data,
        packet.channel,
        state,
        assetManager: assetManager,
        allowServerEvents: packet.isServer,
        // The dedicated server has already applied role authorization above.
        // Peer-hosted games retain the shared API's authority-only default.
        allowManagementRequests: true,
        challengeManager: server.challengeManager,
        userManager: server.userManager,
      );
    } catch (e) {
      server.log('Error processing event: $e', level: LogLevel.error);
    }
    if (process == null) return;
    switch (process) {
      case UpdateServerResponse():
        final event = Event(
          serverEvent: process.main?.data,
          target: process.main?.channel ?? kAnyChannel,
          clientEvent: data,
          source: packet.channel,
          needsUpdate: process.needsUpdate,
          worldName: worldName,
        );
        if (!force) {
          await pluginSystem.fire(event);
          if (event.cancelled) return;
          server.log(
            'Processing event by ${event.source}: ${limitOutput(event.clientEvent)}, answered with ${limitOutput(event.serverEvent)}',
            level: LogLevel.verbose,
          );
        }
        switch (packet.data) {
          case MessageRequest data:
            server.log(
              "Message by ${packet.channel}: ${data.message}",
              level: LogLevel.info,
            );
          default:
        }
        final serverEvent = event.serverEvent;
        if (serverEvent != null) {
          if (packet.isServer) {
            await sendEvent(serverEvent, target: event.target);
          } else {
            await sendAndApply(serverEvent, event.target);
          }
        }
        for (final packet in process.buildUpdatePacketsFor(
          state,
          connectedChannels,
          event.needsUpdate,
        )) {
          await sendEvent(packet.data, target: packet.channel);
        }
        for (final scheduled in event.scheduledEvents) {
          await onClientEvent(scheduled, force: true);
        }
      case KickServerResponse():
        server.kick(packet.channel, process.message);
    }
    if (data is AuthenticateRequest) {
      final user = server.userManager.getUser(packet.channel);
      if (user != null) {
        server.completeAuthentication(packet.channel);
        final validRoles = {
          kDefaultServerRole,
          ...user.roles.where(server.configManager.serverRoles.containsKey),
        };
        if (validRoles.length != user.roles.length ||
            !validRoles.containsAll(user.roles)) {
          await server.userManager.changeRoles(
            '#${packet.channel}',
            validRoles,
          );
        }
      }
    }
    if (data is UserJoined || data is AuthenticateRequest) {
      await server.broadcastServerState(this);
    }
  }

  Future<bool> _handleManagementEvent(
    ClientWorldEvent event,
    Channel actorId,
  ) async {
    final actor = server.userManager.getUser(actorId);
    if (event case UnbanPlayerRequest()) {
      if (actor == null) return true;
      if (await server.userManager.unban(event.userId)) {
        await server.broadcastAllServerStates();
      }
      return true;
    }
    final targetId = switch (event) {
      KickPlayerRequest() => event.player,
      BanPlayerRequest() => event.player,
      PlayerNameChangeRequest() => event.player,
      ServerRoleChangeRequest() => event.player,
      GameRolesChangeRequest() => event.player,
      _ => null,
    };
    final target = targetId == null
        ? null
        : server.userManager.getUser(targetId);
    final targetIsInWorld =
        targetId != null &&
        target != null &&
        server.getUserWorld(targetId) == this;
    final roles = server.configManager.serverRoles;
    switch (event) {
      case KickPlayerRequest():
        if (actor == null ||
            !targetIsInWorld ||
            !canManageServerRoles(actor.roles, target.roles, roles)) {
          return true;
        }
        server.kick(
          event.player,
          KickMessage(reason: KickReason.kick, message: event.reason),
        );
      case BanPlayerRequest():
        if (actor == null ||
            !targetIsInWorld ||
            !canManageServerRoles(actor.roles, target.roles, roles)) {
          return true;
        }
        final changed = await server.userManager.changeBan(
          '#${event.player}',
          banned: true,
          until: event.expiresAt,
          reason: event.reason,
        );
        if (changed) {
          server.kick(
            event.player,
            KickMessage(reason: KickReason.ban, message: event.reason),
          );
        }
      case PlayerNameChangeRequest():
        if (actor == null ||
            !targetIsInWorld ||
            (actorId != event.player &&
                !canManageServerRoles(actor.roles, target.roles, roles))) {
          return true;
        }
        if (await server.userManager.changeName(event.player, event.name)) {
          await server.broadcastAllServerStates();
        }
      case ServerRoleChangeRequest():
        final requestedRoles = event.effectiveRoles;
        if (actor == null ||
            !targetIsInWorld ||
            requestedRoles.any((role) => !roles.containsKey(role)) ||
            !canManageServerRoles(actor.roles, target.roles, roles) ||
            requestedRoles.any(
              (role) => !canAssignServerRole(actor.roles, role, roles),
            )) {
          return true;
        }
        await server.userManager.changeRoles(
          '#${event.player}',
          requestedRoles,
        );
        await server.broadcastServerState(this);
      case GameRolesChangeRequest():
        if (!targetIsInWorld) return true;
        await sendEvent(GameRolesChanged(event.player, event.roles));
      default:
        return false;
    }
    return true;
  }

  @override
  Future<void> process(WorldEvent event, {bool force = true, String? plugin}) =>
      onClientEvent(NetworkerPacket(event, kAuthorityChannel), force: force);

  @override
  Future<void> sendEvent(
    PlayableWorldEvent event, {
    Channel target = kAnyChannel,
    String? plugin,
  }) => server.sendEvent(event, target: target, worldName: worldName);

  List<int> get connectedChannels => server.players.keys
      .where((channel) => server.getUserWorldName(channel) == worldName)
      .toList(growable: false);

  // Only authenticated users able to submit game actions can occupy a
  // script seat. Public broadcasts still go to all connected channels.
  @override
  List<int> get players {
    final roles = server.configManager.serverRoles;
    return connectedChannels
        .where((id) {
          final user = server.userManager.getUser(id);
          return user != null &&
              rolesAllowPermission(user.roles, ServerPermission.play, roles);
        })
        .toList(growable: false);
  }

  @override
  String getScriptState(String plugin) => _scriptStates[plugin] ?? '{}';

  @override
  void setScriptState(String plugin, String state) {
    _scriptStates[plugin] = state;
    if (!_collectingScriptState && !isClosed) {
      unawaited(_saveAutomatically(force: true, collectScriptState: false));
    }
  }

  @override
  Future<void> close() async {
    await save(force: true);
    await pluginSystem.closeAll();
    // Let Bloc drain the sequential reducers, including events from closing hooks.
    await super.close();
    await save(force: true, collectScriptState: false);
  }
}
