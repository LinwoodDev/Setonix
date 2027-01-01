import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:networker/networker.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/helpers/asset.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';

// Keep the entry point used by callbacks registered before a hot reload.
ServerProcessed _compute(
  (ServerWorldEvent, WorldState, List<SignatureMetadata>) m,
) => processServerEvent(m.$1, m.$2, signature: m.$3);

SetonixData _saveState((WorldState, Map<String, String>) data) =>
    data.$1.save().setScriptStates(data.$2);

class _WorldServerInterfaceImpl implements ServerInterface {
  final WorldBloc bloc;

  _WorldServerInterfaceImpl(this.bloc);

  @override
  Future<void> process(
    WorldEvent event, {
    bool force = false,
    required String plugin,
  }) => bloc._process(event);

  @override
  Future<void> sendEvent(
    PlayableWorldEvent event, {
    Channel target = kAnyChannel,
    required String plugin,
  }) async {
    if (event is TableBoundsChanged ||
        event is CellMergeStrategyChanged ||
        event is CellRotated ||
        event is ObjectsChanged) {
      // Trusted script output is applied in the server event queue. Validating
      // against the current state here races earlier queued output (for
      // example, expanding table bounds before laying out a new hand).
      return bloc._send(event as ServerWorldEvent, target);
    }
    await bloc._processEvent(
      NetworkerPacket(event, target),
      allowServerEvents: true,
      triggerPlugin: false,
    );
  }

  @override
  void print(String message, [String? plugin]) {
    // TODO: implement better logging
  }

  @override
  WorldState get state => bloc.state.world;

  @override
  List<int> get players {
    final multiplayer = bloc.state.multiplayer;
    final users = multiplayer.state.userManager;
    // A socket may still be awaiting authentication. The local host can
    // play offline and is never registered as a remote user.
    return [
      kAuthorityChannel,
      for (final id in multiplayer.clients)
        if (users?.getUser(id) != null) id,
    ];
  }

  @override
  String getScriptState(String plugin) => bloc._scriptStates[plugin] ?? '{}';

  @override
  void setScriptState(String plugin, String state) =>
      bloc._setScriptState(plugin, state);
}

class WorldBloc extends Bloc<PlayableWorldEvent, ClientWorldState> {
  late final PluginSystem pluginSystem;
  late final Map<String, String> _scriptStates;
  Future<void>? _saveFuture;
  Timer? _autosave;
  // Null means there is no pending write.
  bool? _pendingScriptCollection;
  bool _collectingScriptState = false;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  (ServerWorldEvent, Completer<void>)? _applying;
  final _activeRequests = <Future<void>>{};
  Future<void>? _closeFuture;

  WorldBloc({
    required MultiplayerCubit multiplayer,
    required ColorScheme colorScheme,
    required SetonixFileSystem fileSystem,
    String? name,
    SetonixData? data,
    GameTable? table,
    GameState gameState = GameState.play,
  }) : super(
         ClientWorldState(
           assetManager: GameAssetManager(fileSystem: fileSystem),
           multiplayer: multiplayer,
           colorScheme: colorScheme,
           world: WorldState(
             name: name,
             data: data ?? SetonixData.empty(),
             table: table ?? data?.getTable() ?? const GameTable(),
             metadata: data?.getMetadata() ?? const FileMetadata(),
             info: data?.getInfo() ?? const GameInfo(),
             gameState: gameState,
           ),
         ),
       ) {
    _scriptStates = Map.from(state.world.data.getScriptStates());
    pluginSystem = PluginSystem(server: _WorldServerInterfaceImpl(this));
    _subscriptions.addAll([
      multiplayer.events.listen(add),
      multiplayer.inits.listen((e) {
        if (e.$1 != kAnyChannel) _networkRequest(NetworkerPacket(null, e.$1));
      }),
      multiplayer.leaves.listen(
        (e) => pluginSystem.runLeaveCallback(e.$1, e.$2),
      ),
      multiplayer.serverEvents.asyncMap(_networkRequest).listen(null),
    ]);

    on<CellSwitched>((event, emit) {
      emit(
        state.copyWith(
          selectedCell: event.selected ? event.cell : state.selectedCell,
          selectedDeck: null,
          showHand: state.world.toolbar.boardHints?.stacks == null,
        ),
      );
    });
    on<ServerWorldEvent>((event, emit) {
      try {
        if (event is AuthenticatedRequested) {
          final multiplayerState = state.multiplayer.state;
          final expected = multiplayerState is MultiplayerConnectedState
              ? multiplayerState.serverIdentity
              : null;
          requireAuthenticationOrigin(event, expected);
        }
        final world = state.world;
        final signature = event is WorldInitialized
            ? state.assetManager.createSignature().values.toList()
            : const <SignatureMetadata>[];
        final processed = _compute((event, world, signature));
        final newWorld = processed.state;
        processed.responses.forEach(process);
        if (newWorld == null) return;
        // A cell selection belongs to the table and the current set of legal
        // moves. Refreshing only toolbar buttons or markers keeps it intact.
        final clearSelection =
            state.selectedCell != null &&
            (world.tableName != newWorld.tableName ||
                !const DeepCollectionEquality().equals(
                  world.toolbar.boardHints?.moves,
                  newWorld.toolbar.boardHints?.moves,
                ));
        emit(
          clearSelection
              ? state.copyWith(
                  world: newWorld,
                  selectedCell: null,
                  showHand: false,
                )
              : state.copyWith(world: newWorld),
        );
        if (newWorld.needsSaveSince(world)) _scheduleSave();
      } on FatalServerEventError catch (e) {
        state.multiplayer.raiseError(e);
      } finally {
        if (identical(_applying?.$1, event)) {
          _applying!.$2.complete();
          _applying = null;
        }
      }
    }, transformer: sequential());
    on<ColorSchemeChanged>((event, emit) {
      emit(state.copyWith(colorScheme: event.colorScheme));
    });
    on<HandChanged>((event, emit) {
      emit(
        state.copyWith(
          showHand:
              event.show ??
              (!state.showHand ||
                  state.selectedDeck != event.deck ||
                  state.selectedCell != null),
          selectedDeck: event.deck,
          selectedCell: null,
        ),
      );
    });
    on<SwitchCellOnMoveChanged>((event, emit) {
      emit(state.copyWith(switchCellOnMove: event.value));
    });
    on<WaypointVisibilityChanged>((event, emit) {
      emit(state.copyWith(showWaypoints: event.value));
    });
    on<TableSwitched>((event, emit) {
      emit(
        state.copyWith.world(
          table: state.world.getTableOrDefault(event.name),
          tableName: event.name,
          data: state.world.data.setTable(
            state.world.table,
            state.world.tableName,
          ),
        ),
      );
    });
    on<DrawerViewChanged>((event, emit) {
      emit(state.copyWith(drawerView: event.view));
    });
    on<SearchTermChanged>((event, emit) {
      emit(state.copyWith(searchTerm: event.term));
    });
    on<ShowDuplicatesChanged>((event, emit) {
      emit(
        state.copyWith(showDuplicates: event.value ?? !state.showDuplicates),
      );
    });
  }

  Future<void> init({bool localPlayer = true}) async {
    if (!state.multiplayer.isClient) {
      await _loadGameMode(state.world.info.gameMode);
      if (localPlayer) {
        await _processEvent(NetworkerPacket(null, kAuthorityChannel));
      }
    }
  }

  void _setScriptState(String plugin, String scriptState) {
    if (_scriptStates[plugin] == scriptState) return;
    _scriptStates[plugin] = scriptState;
    if (!_collectingScriptState) _scheduleSave(collectScriptState: false);
  }

  // One action can change several cells, the notes and script storage.
  // Batch those changes without holding up input or postponing saves indefinitely.
  void _scheduleSave({bool collectScriptState = true}) {
    // Closing hooks restore the board. The final write includes those changes
    // without starting another WorldSaving while Luau is shutting down.
    if (state.name == null || _closeFuture != null) return;
    _pendingScriptCollection =
        collectScriptState || _pendingScriptCollection == true;
    if (_saveFuture != null) return;
    _autosave ??= Timer(const Duration(milliseconds: 100), () {
      unawaited(save(collectScriptState: false).catchError(addError));
    });
  }

  Future<void> save({bool collectScriptState = true}) {
    _autosave?.cancel();
    _autosave = null;
    _pendingScriptCollection =
        collectScriptState || _pendingScriptCollection == true;
    return _saveFuture ??= Future<void>.microtask(_savePending);
  }

  Future<void> _savePending() async {
    try {
      while (_pendingScriptCollection != null) {
        final collectScriptState = _pendingScriptCollection!;
        _pendingScriptCollection = null;
        if (collectScriptState) {
          _collectingScriptState = true;
          try {
            await pluginSystem.collectState();
          } finally {
            _collectingScriptState = false;
          }
        }
        final world = state.world;
        final name = world.name;
        if (name == null) continue;
        final data = await compute(_saveState, (world, Map.of(_scriptStates)));
        await state.fileSystem.worldSystem.updateFile(name, data);
      }
    } finally {
      _saveFuture = null;
    }
  }

  Future<void> _processEvent(
    NetworkerPacket<WorldEvent?> data, {
    bool allowServerEvents = false,
    bool triggerPlugin = true,
  }) async {
    final multiplayer = state.multiplayer;
    final rawMultiplayerState = multiplayer.state;
    final multiplayerState = rawMultiplayerState is MultiplayerConnectedState
        ? rawMultiplayerState
        : null;
    final challengeManager = multiplayerState?.challengeManager;
    final inputEvent = data.data;
    if (multiplayer.isServer &&
        data.channel != kAuthorityChannel &&
        inputEvent is AuthenticateRequest &&
        !multiplayer.allowAuthenticationAttempt(data.channel)) {
      multiplayer.kick(data.channel);
      return;
    }
    if (multiplayer.isServer &&
        challengeManager != null &&
        inputEvent is ClientWorldEvent &&
        inputEvent is! AuthenticateRequest &&
        multiplayerState?.userManager.getUser(data.channel) == null) {
      return;
    }
    final value = await processClientEvent(
      inputEvent,
      data.channel,
      state.world,
      assetManager: state.assetManager,
      userManager: state.multiplayer.state.userManager,
      challengeManager: challengeManager,
      allowServerEvents: allowServerEvents,
    );
    if (value == null) return;
    switch (value) {
      case UpdateServerResponse():
        if (inputEvent is AuthenticateRequest &&
            multiplayerState?.userManager.getUser(data.channel) != null) {
          multiplayer.completeAuthentication(data.channel);
        }
        final event = Event(
          serverEvent: value.main?.data,
          // Script sends already carry the recipient. The ordinary server
          // event reducer defaults to broadcasting, even for private dialogs.
          target: !triggerPlugin && inputEvent is ServerWorldEvent
              ? data.channel
              : value.main?.channel ?? kAnyChannel,
          clientEvent:
              data.data ??
              UserJoined(
                channel: data.channel,
                info: const ConnectionInfoMapper().decode({}),
              ),
          source: data.channel,
          needsUpdate: value.needsUpdate,
          worldName: state.world.name ?? '',
        );
        if (triggerPlugin) {
          await pluginSystem.fire(event);
          if (event.cancelled) return;
        }

        if (!identical(rawMultiplayerState, multiplayer.state)) return;
        var result = event.serverEvent;
        if (result != null) {
          if (inputEvent == null &&
              data.channel == kAuthorityChannel &&
              result is WorldInitialized) {
            // Keep the host's full table when initializing its local player.
            result = result.copyWith(table: null, gameRoleMembers: null);
          }
          await _send(
            result,
            event.target,
            waitForBloc:
                multiplayer.isServer && triggerPlugin && inputEvent != null,
          );
        }
        final clients = multiplayer.isConnected
            ? multiplayer.clients
            : {kAuthorityChannel};
        for (final update in value.buildUpdatePacketsFor(
          state.world,
          clients,
          event.needsUpdate,
        )) {
          await _send(update.data, update.channel);
        }

        for (final scheduled in event.scheduledEvents) {
          await _processEvent(
            scheduled,
            allowServerEvents: true,
            triggerPlugin: false,
          );
        }
      case KickServerResponse():
        multiplayer.kick(data.channel);
    }
  }

  Future<void> _send(
    ServerWorldEvent event,
    Channel target, {
    bool waitForBloc = false,
  }) async {
    final multiplayer = state.multiplayer;
    multiplayer.sendServer(event, target);
    final local =
        target == kAnyChannel ||
        target == kAuthorityChannel ||
        target == state.world.id;
    if (multiplayer.isClient || !local) return;
    if (!waitForBloc) return add(event);
    // The next request must validate against the result of this handler.
    final applied = Completer<void>();
    _applying = (event, applied);
    add(event);
    await applied.future;
  }

  Future<void> _networkRequest(NetworkerPacket<WorldEvent?> packet) =>
      _trackRequest(_processEvent(packet).catchError(addError));

  Future<void> _trackRequest(Future<void> request) async {
    _activeRequests.add(request);
    try {
      await request;
    } finally {
      _activeRequests.remove(request);
    }
  }

  Future<void> process(WorldEvent event) {
    if (_closeFuture != null || isClosed) return Future.value();
    return _trackRequest(_process(event));
  }

  // Scripts already running may still emit events during shutdown.
  Future<void> _process(WorldEvent event) async {
    switch (event) {
      case LocalWorldEvent e:
        add(e);
      case ClientWorldEvent e:
        if (state.multiplayer.isConnected) {
          state.multiplayer.send(e);
        } else {
          await _processEvent(
            NetworkerPacket(e, kAuthorityChannel),
            allowServerEvents: true,
          );
        }
      case ServerWorldEvent e:
        add(e);
    }
  }

  Future<void> _loadGameMode(ItemLocation? location) async {
    await pluginSystem.closeAll();
    await pluginSystem.registerPlugin('', SetonixPlugin.new);
    try {
      if (location == null) return;
      await pluginSystem.loadGameMode(state.assetManager, location);
    } catch (e) {
      if (kDebugMode) {
        print('Error loading game mode: $e');
      }
    }
  }

  @override
  Future<void> close() => _closeFuture ??= () async {
    _autosave?.cancel();
    _autosave = null;
    try {
      await Future.wait(_subscriptions.map((s) => s.cancel()));
      await Future.wait(_activeRequests);
      await save();
      await pluginSystem.closeAll();
      await super.close();
      await save(collectScriptState: false);
    } catch (_) {
      // The game page lets the player retry a failed save.
      _closeFuture = null;
      rethrow;
    }
  }();
}
