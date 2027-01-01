import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networker/networker.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';

class _Network extends Fake implements NetworkService {
  @override
  Future<void> sendServerInfo(LanProperty property) async {}

  @override
  void cancelServerInfo() {}
}

class _Multiplayer extends MultiplayerCubit {
  _Multiplayer() : super(_Network());

  final updates = StreamController<PlayableWorldEvent>.broadcast();

  @override
  Stream<PlayableWorldEvent> get events => updates.stream;
}

WorldBloc _open(MultiplayerCubit multiplayer) => WorldBloc(
  multiplayer: multiplayer,
  colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
  fileSystem: SetonixFileSystem(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'scripts can seat the local host and registered guest connections',
    () async {
      final session = MultiplayerCubit(_Network());
      addTearDown(session.close);
      final world = _open(session);
      addTearDown(world.close);
      final server = world.pluginSystem.server;
      expect(server.players, [kAuthorityChannel]);
      await session.createSocket(port: 0);
      final host = session.state as MultiplayerConnectedState;
      final socket = await WebSocket.connect(
        addSetonixProtocolVersion(host.networker.address.replace(scheme: 'ws'))
            .toString(),
      );
      addTearDown(socket.close);
      await socket.asBroadcastStream().first;
      final guest = session.clients.single;
      expect(server.players, [kAuthorityChannel, guest]);
      // A connected channel without an authenticated user is not a player.
      host.userManager.removeUser(guest);
      expect(session.clients, contains(guest));
      expect(server.players, [kAuthorityChannel]);
      await host.userManager.addUser(guest);
      expect(server.players, [kAuthorityChannel, guest]);
    },
  );

  test(
    'a guest’s move targets and decisions stay off the host board',
    () async {
      final session = _Multiplayer();
      addTearDown(session.close);
      addTearDown(session.updates.close);
      final world = _open(session);
      addTearDown(world.close);
      final server = world.pluginSystem.server;
      await server.sendEvent(
        const ToolbarUpdated(GameToolbar(boardHints: BoardHints(moves: []))),
        target: 2,
        plugin: 'test',
      );
      await server.sendEvent(
        DialogOpened(GameDialog(id: 'guest', title: 'Choose a piece')),
        target: 2,
        plugin: 'test',
      );
      final delivered = world.stream.firstWhere(
        (s) => s.world.dialogs.isNotEmpty && s.world.dialogs.last.id == 'host',
      );
      await server.sendEvent(
        DialogOpened(GameDialog(id: 'host', title: 'Resign?')),
        target: 0,
        plugin: 'test',
      );
      final state = (await delivered).world;
      expect(state.toolbar.boardHints, isNull);
      expect(state.dialogs.single.id, 'host');
    },
  );

  test(
    'each world detaches its network stream as soon as close starts',
    () async {
      final session = _Multiplayer();
      addTearDown(session.close);
      addTearDown(session.updates.close);
      for (var i = 0; i < 3; i++) {
        final world = _open(session);
        expect(session.updates.hasListener, isTrue);
        final closing = world.close();
        expect(session.updates.hasListener, isFalse);
        session.updates.add(MetadataChanged(const FileMetadata(name: 'late')));
        await closing;
        await world.close();
        expect(world.state.world.metadata.name, isNot('late'));
      }
    },
  );

  test('closing waits for an offline script and ignores later input', () async {
    final session = _Multiplayer();
    addTearDown(session.close);
    addTearDown(session.updates.close);
    final world = _open(session);
    final entered = Completer<void>();
    final release = Completer<void>();
    final seen = <String>[];
    await world.pluginSystem.registerPlugin('game', (server) {
      final plugin = SetonixPlugin(server);
      plugin.eventSystem.on<MessageRequest>((event) async {
        seen.add(event.clientEvent.message);
        if (!entered.isCompleted) entered.complete();
        await release.future;
        event.cancelled = true;
      });
      return plugin;
    });

    final action = world.process(MessageRequest('first'));
    await entered.future.timeout(const Duration(seconds: 5));
    final closing = world.close();
    final lateAction = world.process(MessageRequest('late'));
    await Future<void>.delayed(Duration.zero);
    final loaded = world.pluginSystem.plugins.contains('game');
    release.complete();
    await Future.wait([action, lateAction, closing]);

    expect(loaded, isTrue);
    expect(seen, ['first']);
    expect(world.pluginSystem.plugins, isEmpty);
  });

  test(
    'disconnect discards a pending request from the old host session',
    () async {
      final session = MultiplayerCubit(_Network());
      final world = _open(session);
      final entered = Completer<void>();
      final release = Completer<void>();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await world.close();
        await session.close();
      });
      await session.createSocket(port: 0);
      expect(session.isServer, isTrue);
      final seen = <String>[];
      await world.pluginSystem.registerPlugin('delay', (interface) {
        final plugin = SetonixPlugin(interface);
        plugin.eventSystem.on<MessageRequest>((event) async {
          seen.add(event.clientEvent.message);
          if (!entered.isCompleted) entered.complete();
          await release.future;
        });
        return plugin;
      });
      final first = world.process(MessageRequest('first'));
      await entered.future.timeout(const Duration(seconds: 5));
      final stale = world.process(MessageRequest('stale'));
      await session.disconnect();
      release.complete();
      await Future.wait([first, stale]);
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['first']);
      expect(world.state.world.messages, isEmpty);
    },
  );

  test(
    'host validates hybrid moves once and drains accepted work on close',
    () async {
      final session = MultiplayerCubit(_Network());
      final world = _open(session);
      final release = Completer<void>();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await world.close();
        await session.close();
      });
      await session.createSocket(port: 0);
      final host = session.state as MultiplayerConnectedState;
      final address = host.networker.address;
      final socket = await WebSocket.connect(
        addSetonixProtocolVersion(address.replace(scheme: 'ws')).toString(),
      );
      addTearDown(socket.close);
      final messages = socket.asBroadcastStream();
      await messages.first;
      const origin = VectorDefinition(0, 0);
      const target = VectorDefinition(1, 0);
      final seeded = world.stream.first;
      world.add(
        ObjectsChanged(GlobalVectorDefinition('', 0, 0), [
          GameObject(ItemLocation('core', 'piece')),
        ]),
      );
      await seeded;
      final entered = Completer<void>();
      await world.pluginSystem.registerPlugin('delay', (interface) {
        final plugin = SetonixPlugin(interface);
        plugin.eventSystem.on<ObjectsMoved>((event) async {
          entered.complete();
          await release.future;
        });
        return plugin;
      });
      socket.add(ObjectsMoved('', [0], origin, target).toJson().codeUnits);
      await entered.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(Duration.zero);
      expect(world.state.world.table.getCell(origin).objects, hasLength(1));
      final closing = world.close();
      release.complete();
      await closing;
      expect(world.state.world.table.getCell(target).objects, hasLength(1));
    },
  );
}
