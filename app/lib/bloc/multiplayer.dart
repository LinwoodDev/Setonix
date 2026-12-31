import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography_plus/cryptography_plus.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:networker/networker.dart';
import 'package:networker_socket/client.dart';
import 'package:networker_socket/server.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:swamp_api/swamp_api.dart';

part 'multiplayer.mapper.dart';

enum ConnectionTechnology {
  webSocket,
  swamp;

  static ConnectionTechnology fromScheme(String scheme) {
    if (NetworkerSocketClient.supportedSchemes.contains(scheme)) {
      return webSocket;
    }
    return swamp;
  }
}

Future<String> _swampAuthenticationOrigin(SwampConnection connection) async {
  final e2ee = connection.e2eePipe;
  if (e2ee == null) {
    throw const FormatException(
      'Authenticated Swamp connections require end-to-end encryption.',
    );
  }
  final key = await e2ee.secretKey.extractBytes();
  return generateFingerprint(Uint8List.fromList(key));
}

@MappableClass()
sealed class MultiplayerState with MultiplayerStateMappable {
  const MultiplayerState();

  bool get isConnected => this is MultiplayerConnectedState;
  bool get isClient => false;
  bool get isServer => false;

  UserManager? get userManager => null;
}

@MappableClass()
final class MultiplayerDisabledState extends MultiplayerState
    with MultiplayerDisabledStateMappable {}

@MappableClass()
final class MultiplayerConnectingState extends MultiplayerState
    with MultiplayerConnectingStateMappable {}

@MappableClass()
final class MultiplayerDisconnectedState extends MultiplayerState
    with MultiplayerDisconnectedStateMappable {
  final MultiplayerConnectedState? oldState;
  final Object? error;

  MultiplayerDisconnectedState({this.error, this.oldState});

  bool get canReconnect => oldState != null;
}

@MappableClass()
final class MultiplayerConnectedState extends MultiplayerState
    with MultiplayerConnectedStateMappable {
  final NetworkerBase networker;
  final SimpleNetworkerPipe<WorldEvent> pipe;
  @override
  final UserManager userManager = UserManager();
  final ChallengeManager? challengeManager;
  final String? serverIdentity;

  MultiplayerConnectedState(
    this.networker,
    this.pipe, {
    bool authenticatePeers = false,
    this.serverIdentity,
  }) : challengeManager = authenticatePeers
           ? ChallengeManager(
               serverId:
                   serverIdentity ??
                   (throw ArgumentError(
                     'Authenticated hosting requires a secure origin.',
                   )),
             )
           : null;

  bool get hasSecureAuthenticationTransport => serverIdentity != null;

  // Swamp uses the same connection type for both roles. Only a client
  // supplies a room ID when setting up the connection.
  NetworkerServerMixin? get server => switch (networker) {
    SwampConnection connection when connection.roomId == null => connection,
    NetworkerServer connection => connection,
    _ => null,
  };

  @override
  bool get isClient => !isServer;
  @override
  bool get isServer => server != null;

  Set<Channel> get clients {
    final channels = server?.clientConnections ?? <Channel>{};
    if (challengeManager == null) return channels;
    return channels.where((id) => userManager.getUser(id) != null).toSet();
  }

  Stream<Set<Channel>>? get clientChange =>
      server?.clientChange.map((_) => clients);

  Future<Uri> getShareAddress() async {
    if (networker is SwampConnection) {
      return (networker as SwampConnection).getSecureAddress();
    }
    if (networker is NetworkerSocketServer) {
      final ip = await NetworkInfo().getWifiIP();
      return Uri(
        scheme: 'ws',
        host: ip ?? InternetAddress.loopbackIPv4.address,
        port: (networker as NetworkerSocketServer).port,
      );
    }
    return networker.address;
  }
}

class MultiplayerCubit extends Cubit<MultiplayerState> {
  final NetworkService networkService;
  final Duration connectionTimeout;
  final Future<void> Function(MultiplayerCubit, Uri)? onSwampGuestRejected;
  NetworkerBase? _connection;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  (Uri, ConnectionTechnology)? _lastConnection;
  int _connectionAttempt = 0;
  final StreamController<PlayableWorldEvent> _eventController =
      StreamController.broadcast();

  Stream<PlayableWorldEvent> get events => _eventController.stream;

  final _serverEventController =
      StreamController<(int, NetworkerPacket<ClientWorldEvent>)>.broadcast();

  Stream<NetworkerPacket<ClientWorldEvent>> get serverEvents =>
      _serverEventController.stream
          .where((e) => e.$1 == _connectionAttempt)
          .map((e) => e.$2);

  final StreamController<(Channel, ConnectionInfo)> _initController =
      StreamController.broadcast();

  Stream<(Channel, ConnectionInfo)> get inits => _initController.stream;

  final StreamController<(Channel, ConnectionInfo)> _leaveController =
      StreamController.broadcast();
  Stream<(Channel, ConnectionInfo)> get leaves => _leaveController.stream;

  FatalServerEventError? _fatalError;
  final Map<Channel, Timer> _authenticationTimers = {};
  final AuthenticationRateLimiter _authenticationRateLimiter =
      AuthenticationRateLimiter();

  MultiplayerCubit(
    this.networkService, {
    this.connectionTimeout = kTimeoutDelay,
    this.onSwampGuestRejected,
  }) : super(MultiplayerDisabledState());

  bool get isConnected => state.isConnected;
  bool get isClient => state.isClient;
  bool get isServer => state.isServer;

  Set<Channel> get clients {
    final state = this.state;
    if (state is! MultiplayerConnectedState) return {};
    return state.clients;
  }

  Future<MultiplayerConnectedState> _addNetworker(
    NetworkerBase base, {
    bool authenticatePeers = false,
    String? serverIdentity,
  }) async {
    final transformer = NetworkerPipeTransformer<String, WorldEvent>(
      WorldEventMapper.fromJson,
      (e) => (e is ServerWorldEvent ? protectServerEvent(e) : e).toJson(),
    );
    final pipe = SimpleNetworkerPipe<WorldEvent>();
    final connectedState = MultiplayerConnectedState(
      base,
      pipe,
      authenticatePeers: authenticatePeers,
      serverIdentity: serverIdentity,
    );
    final stringPlugin = StringNetworkerPlugin();
    final server = connectedState.server;
    final NetworkerPipe<Uint8List, dynamic> messages = base is SwampConnection
        ? base.messagePipe
        : base;
    messages.connect(
      FilteredNetworkerPipe<Uint8List>(
        filterDecoded: (data, channel) =>
            data.length <= kMaxNetworkEventBytes &&
            (base is! SwampConnection ||
                (server == null
                    ? channel == kAuthorityChannel
                    : channel > kAuthorityChannel)),
      )..connect(stringPlugin..connect(transformer)),
    );
    transformer.connect(pipe);
    if (server == null) {
      _subscriptions.add(transformer.read.listen(_onServerEvent));
    } else {
      if (authenticatePeers) {
        await connectedState.userManager.addUser(kAuthorityChannel);
        if (!identical(_connection, base)) {
          throw StateError('Swamp hosting was cancelled.');
        }
      }
      _subscriptions.addAll([
        server.clientConnect.listen((event) => _onJoin(event, connectedState)),
        server.clientDisconnect.listen(
          (event) => _onLeft(event, connectedState),
        ),
        connectedState.userManager.changes.listen((_) {
          // A connected socket may still be waiting for authentication.
          final players = [
            const PlayerInfo(id: kAuthorityChannel),
            for (final id in server.clientConnections)
              if (connectedState.userManager.getUser(id) case final user?)
                PlayerInfo(id: id, name: user.name),
          ];
          final update = ServerStateUpdated(ServerState(players: players));
          _eventController.add(update);
          for (final player in players.skip(1)) {
            pipe.sendMessage(update, player.id);
          }
        }),
        transformer.read.listen((p) => _onClientEvent(p.data, p.channel)),
      ]);
    }
    return connectedState;
  }

  void _onClientEvent(WorldEvent event, Channel channel) {
    if (event is ClientWorldEvent) {
      _serverEventController.add((
        _connectionAttempt,
        NetworkerPacket(event, channel),
      ));
    }
  }

  void _onServerEvent(NetworkerPacket<WorldEvent> event) {
    final data = event.data;
    if (data is ServerWorldEvent) {
      _eventController.add(data);
    }
  }

  @override
  Future<void> close() async {
    await disconnect(false);
    return super.close();
  }

  Future<void> disconnect([bool emit = true]) async {
    _connectionAttempt++;
    final state = this.state;
    await _closeConnection();
    for (final timer in _authenticationTimers.values) {
      timer.cancel();
    }
    _authenticationTimers.clear();
    _authenticationRateLimiter.clear();
    if (state is MultiplayerConnectedState &&
        state.networker is NetworkerSocketServer) {
      networkService.cancelServerInfo();
    }
    if (emit && !isClosed) {
      if (state is MultiplayerConnectedState && state.isServer) {
        _eventController.add(const ServerStateUpdated(ServerState()));
        this.emit(MultiplayerDisabledState());
      } else if (state is MultiplayerConnectedState ||
          state is MultiplayerConnectingState) {
        this.emit(
          MultiplayerDisconnectedState(
            oldState: state is MultiplayerConnectedState ? state : null,
            error: _fatalError,
          ),
        );
      }
    }
    _fatalError = null;
  }

  Future<void> _closeConnection() async {
    final connection = _connection;
    _connection = null;
    final cancellations = _subscriptions.map((s) => s.cancel()).toList();
    _subscriptions.clear();
    await Future.wait(cancellations);
    await connection?.close();
  }

  Future<void> connect(Uri uri, [ConnectionTechnology? technology]) =>
      switch (technology ?? ConnectionTechnology.fromScheme(uri.scheme)) {
        ConnectionTechnology.webSocket => connectSocket(uri),
        ConnectionTechnology.swamp => connectSwamp(uri),
      };

  Future<void> connectSwamp(Uri address, {String? accessToken}) =>
      _connectClient(
        address,
        ConnectionTechnology.swamp,
        accessToken: accessToken,
      );

  Future<void> connectSocket(Uri address) =>
      _connectClient(address, ConnectionTechnology.webSocket);

  Future<void> _connectClient(
    Uri address,
    ConnectionTechnology technology, {
    String? accessToken,
  }) async {
    final attempt = ++_connectionAttempt;
    _lastConnection = (address, technology);
    bool isCurrent() => !isClosed && attempt == _connectionAttempt;
    NetworkerBase? connection;
    MultiplayerConnectedState? connectedState;
    try {
      emit(MultiplayerConnectingState());
      _fatalError = null;
      await _closeConnection();
      if (!isCurrent()) return;
      String? serverIdentity;
      if (technology == ConnectionTechnology.webSocket) {
        final property = await networkService
            .fetchRequiredInfo(address)
            .timeout(connectionTimeout);
        if (!isCurrent()) return;
        final versionedAddress = addSetonixProtocolVersion(
          address,
          version: property.requireProtocol(),
        );
        connection = NetworkerSocketClient(versionedAddress);
        serverIdentity = trustedAuthenticationOrigin(versionedAddress);
      } else {
        final swamp = await SwampConnection.buildSecure(
          address,
          AesGcm.with256bits(),
          role: SwampRole.join,
          accessToken: accessToken,
        );
        connection = swamp;
        serverIdentity = await _swampAuthenticationOrigin(swamp);
      }
      if (!isCurrent()) {
        await connection.close();
        return;
      }
      final client = connection;
      _connection = client;
      connectedState = await _addNetworker(
        client,
        serverIdentity: serverIdentity,
      );
      if (!isCurrent()) return;
      void onDisconnected([Object? error]) {
        if (!isCurrent() || !identical(_connection, client)) return;
        // The Swamp handshake distinguishes guest rejection from a disconnect.
        if (client is SwampConnection && state is MultiplayerConnectingState) {
          return;
        }
        final closeReason = client is NetworkerSocketClient
            ? client.closeReason
            : null;
        emit(
          MultiplayerDisconnectedState(
            oldState: connectedState,
            error:
                _fatalError ??
                error ??
                (closeReason == null
                    ? null
                    : KickMessage.fromString(closeReason)),
          ),
        );
        _fatalError = null;
      }

      _subscriptions.add(
        client.onClosed.listen(
          (_) => onDisconnected(),
          onError: (Object error) => onDisconnected(error),
        ),
      );
      final ready = client is SwampConnection
          ? client.initRoom()
          : Future<void>.sync(client.init);
      await ready.timeout(connectionTimeout);
      if (!isCurrent() || state is! MultiplayerConnectingState) return;
      if (!client.isOpen) throw StateError('The connection was closed.');
      emit(connectedState);
    } catch (e) {
      if (!isCurrent()) return;
      await _closeConnection();
      if (!isCurrent()) return;
      if (e is SwampAuthenticationException && accessToken == null) {
        // Keep the loading screen while the user decides whether to retry.
        // A retry or cancellation starts a new attempt or closes this cubit.
        await onSwampGuestRejected?.call(this, address);
        if (!isCurrent()) return;
      }
      emit(MultiplayerDisconnectedState(oldState: connectedState, error: e));
    }
  }

  Future<void> createSwamp(Uri uri, {String? accessToken}) async {
    final attempt = ++_connectionAttempt;
    await _closeConnection();
    final server = await SwampConnection.buildSecure(
      uri,
      AesGcm.with256bits(),
      role: SwampRole.host,
      accessToken: accessToken,
    );
    try {
      final serverIdentity = await _swampAuthenticationOrigin(server);
      if (isClosed || attempt != _connectionAttempt) {
        throw StateError('Swamp hosting was cancelled.');
      }
      _connection = server;
      await server.initRoom().timeout(connectionTimeout);
      if (isClosed || attempt != _connectionAttempt) {
        throw StateError('Swamp hosting was cancelled.');
      }
      final connected = await _addNetworker(
        server,
        authenticatePeers: true,
        serverIdentity: serverIdentity,
      );
      if (server.isClosed) throw StateError('The Swamp connection was closed.');
      _subscriptions.add(
        server.onClosed.listen(
          (_) => disconnect(),
          onError: (Object _) => disconnect(),
        ),
      );
      emit(connected);
    } catch (_) {
      if (identical(_connection, server)) {
        await _closeConnection();
      } else {
        await server.close();
      }
      rethrow;
    }
  }

  Future<void> createSocket({GameProperty? property, int? port}) async {
    try {
      port ??= kDefaultPort;
      final prop = (property ?? GameProperty.defaultProperty).copyWith(
        protocolVersions: kSetonixServerProtocolVersions,
        protocolCapabilities: kSetonixProtocolCapabilities,
      );
      final server = NetworkerSocketServer(
        InternetAddress.loopbackIPv4,
        port,
        filterConnections: buildFilterConnections(
          loadProperty: (_) {
            final state = this.state;
            if (state is! MultiplayerConnectedState) return prop;
            final networker = state.networker;
            if (networker is! NetworkerServer) return prop;
            return prop.copyWith(
              currentPlayers: networker.clientConnections.length,
            );
          },
        ),
      );
      _connection = server;
      final state = await _addNetworker(server);
      await server.init();
      networkService.sendServerInfo(
        LanProperty(
          description: prop.description,
          hasThumbnail: prop.hasThumbnail,
          port: port,
          protocolVersions: prop.protocolVersions,
          protocolCapabilities: prop.protocolCapabilities,
        ),
      );
      emit(state);
    } catch (e) {
      emit(MultiplayerDisconnectedState(error: e));
    }
  }

  void send(WorldEvent event) {
    final state = this.state;
    if (state is! MultiplayerConnectedState) return;
    if (event is LocalWorldEvent) return;
    if (event is! ClientWorldEvent) return;
    if (state.isServer) {
      _onClientEvent(event, kAuthorityChannel);
    } else {
      state.pipe.sendMessage(
        event,
        state.networker is SwampConnection ? kAuthorityChannel : kAnyChannel,
      );
    }
  }

  void sendServer(ServerWorldEvent event, [Channel channel = kAnyChannel]) {
    final state = this.state;
    if (state is! MultiplayerConnectedState) return;
    if (state.server is SwampConnection) {
      // The relay can admit peers before their Setonix account challenge
      // completes. Send game data only to players the host has registered.
      if (channel == kAuthorityChannel) return;
      if (channel == kAnyChannel) {
        for (final player in state.clients) {
          state.pipe.sendMessage(event, player);
        }
        return;
      }
      if (event is! AuthenticatedRequested &&
          state.userManager.getUser(channel) == null) {
        return;
      }
    }
    state.pipe.sendMessage(event, channel);
  }

  Future<void> reconnect() async {
    if (state is! MultiplayerDisconnectedState) return;
    final connection = _lastConnection;
    if (connection == null) return;
    await connect(connection.$1, connection.$2);
  }

  Future<void> raiseError(FatalServerEventError e) async {
    _fatalError = e;
    disconnect();
  }

  void _onLeft(
    (Channel, ConnectionInfo) event,
    MultiplayerConnectedState connectedState,
  ) {
    _leaveController.add(event);
    _authenticationTimers.remove(event.$1)?.cancel();
    connectedState.challengeManager?.removeChallenge(event.$1);
    connectedState.userManager.removeUser(event.$1);
  }

  void _onJoin(
    (Channel, ConnectionInfo) event,
    MultiplayerConnectedState connectedState,
  ) {
    _initController.add(event);
    final challengeManager = connectedState.challengeManager;
    // The world registers guests when processing their join event.
    if (challengeManager == null) return;
    _authenticationTimers[event.$1] = Timer(challengeManager.ttl, () {
      if (connectedState.userManager.getUser(event.$1) != null) {
        return;
      }
      challengeManager.removeChallenge(event.$1);
      kick(event.$1);
    });
  }

  void completeAuthentication(Channel channel) {
    _authenticationTimers.remove(channel)?.cancel();
  }

  bool allowAuthenticationAttempt(Channel channel) {
    final current = state;
    if (current is! MultiplayerConnectedState) return false;
    final info = current.server?.getConnectionInfo(channel);
    if (info == null) return false;
    // Swamp only exposes the relay address, shared by every player.
    final source = info is SwampClientConnectionInfo
        ? 'swamp/$channel'
        : info.address.host;
    return _authenticationRateLimiter.allow(source);
  }

  void kick(Channel channel) {
    final current = state;
    if (current is! MultiplayerConnectedState) return;
    final server = current.server;
    if (server is SwampConnection) {
      server.kickPlayer(channel);
    } else {
      server?.closeConnection(channel);
    }
  }
}
