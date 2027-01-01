import 'dart:io';

import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

Future<SetonixServer> _start({required bool accountRequired}) async {
  final directory = await Directory.systemTemp.createTemp('setonix-roster-');
  addTearDown(() => directory.delete(recursive: true));
  final server = await SetonixServer.load(
    rootPath: directory.path,
    argsConfig: SetonixConfig(
      host: '127.0.0.1',
      port: 0,
      accountRequired: accountRequired,
      autosave: false,
    ),
  );
  addTearDown(server.close);
  await server.init();
  return server;
}

Future<Stream<WorldEvent>> _connect(SetonixServer server) async {
  final socket = await WebSocket.connect(
    addSetonixProtocolVersion(server.address!).toString(),
  );
  addTearDown(socket.close);
  return socket
      .map(
        (raw) => WorldEventMapper.fromJson(
          raw is String ? raw : String.fromCharCodes(raw as List<int>),
        ),
      )
      .asBroadcastStream();
}

void main() {
  test(
    'a connection awaiting authentication occupies no script seat',
    () async {
      final server = await _start(accountRequired: true);
      final events = await _connect(server);
      final challenge = await events.firstWhere(
        (e) => e is AuthenticatedRequested,
      ) as AuthenticatedRequested;
      final world = server.defaultWorld;
      expect(world.connectedChannels, [challenge.channel]);
      expect(world.pluginSystem.server.players, isEmpty);
    },
  );

  test(
    'script seats respect play permission without filtering broadcasts',
    () async {
      final server = await _start(accountRequired: false);
      await server.configManager.setServerRoles({
        ...kDefaultServerRoles,
        kDefaultServerRole: const ServerRoleDefinition(name: 'Observer'),
      });
      final events = await _connect(server);
      final joined = await events.firstWhere(
        (e) => e is WorldInitialized,
      ) as WorldInitialized;
      final id = joined.id!;
      final world = server.defaultWorld;
      expect(world.pluginSystem.server.players, isEmpty);
      final roster = events.firstWhere((e) => e is ServerStateUpdated);
      await server.broadcastServerState(world);
      expect((await roster as ServerStateUpdated).state.players.single.id, id);
      final message = events.firstWhere((e) => e is MessageSent);
      await world.sendEvent(MessageSent(kAuthorityChannel, 'Welcome'));
      expect((await message as MessageSent).message, 'Welcome');

      await server.userManager.changeRoles('#$id', {'moderator'});
      expect(world.pluginSystem.server.players, [id]);
      await server.userManager.changeRoles('#$id', {});
      expect(world.pluginSystem.server.players, isEmpty);
      expect(world.connectedChannels, [id]);
    },
  );
}
