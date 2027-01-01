import 'dart:async';
import 'dart:io';

import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

void main() {
  test(
    'two sockets converge after a conflict, disconnect and rejoin',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'setonix-clients-',
      );
      final server = await SetonixServer.load(
        rootPath: directory.path,
        argsConfig: const SetonixConfig(
          host: '127.0.0.1',
          port: 0,
          autosave: false,
          accountRequired: false,
        ),
      );
      final sockets = <WebSocket>[];
      final release = Completer<void>();
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await server.close();
        for (final socket in sockets) {
          await socket.close();
        }
        await directory.delete(recursive: true);
      });
      await server.init();
      final world = server.defaultWorld;
      final ready = world.stream.first;
      world.add(
        ObjectsChanged(GlobalVectorDefinition('', 0, 0), [
          GameObject(ItemLocation('core', 'piece')),
        ]),
      );
      await ready;
      final uri = addSetonixProtocolVersion(
        server.address!.replace(scheme: 'ws'),
      );
      Future<Stream<WorldEvent>> connect() async {
        final socket = await WebSocket.connect(uri.toString());
        sockets.add(socket);
        return socket
            .map(
              (raw) => WorldEventMapper.fromJson(
                raw is String ? raw : String.fromCharCodes(raw as List<int>),
              ),
            )
            .asBroadcastStream();
      }

      Future<WorldInitialized> initial(Stream<WorldEvent> events) async =>
          await events.firstWhere((e) => e is WorldInitialized)
              as WorldInitialized;
      final one = await connect();
      final initialOne = await initial(one);
      final two = await connect();
      final initialTwo = await initial(two);
      final entered = Completer<void>();
      world.eventSystem.on<ObjectsMoved>((event) async {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      });
      const origin = VectorDefinition(0, 0);
      const target = VectorDefinition(1, 0);
      final moves = [<ObjectsMoved>[], <ObjectsMoved>[]];
      final finished = [
        for (final (index, events) in [one, two].indexed)
          events.firstWhere((e) {
            if (e is ObjectsMoved) moves[index].add(e);
            return e is MessageSent && e.message == 'done';
          }),
      ];
      sockets.first.add(
        ObjectsMoved('', [0], origin, target).toJson().codeUnits,
      );
      await entered.future;
      sockets.last.add(
        ObjectsMoved(
          '',
          [0],
          origin,
          const VectorDefinition(2, 0),
        ).toJson().codeUnits,
      );
      sockets.last.add(MessageRequest('done').toJson().codeUnits);
      release.complete();
      await Future.wait(finished);
      expect(moves, everyElement(hasLength(1)));
      for (final (index, init) in [initialOne, initialTwo].indexed) {
        final view = WorldState(data: SetonixData.empty(), table: init.table!);
        final applied = processServerEvent(
          moves[index].single,
          view,
          signature: [],
        ).state!;
        expect(applied.table.toMap(), world.state.table.toMap());
        expect(applied.table.getCell(target).objects, hasLength(1));
      }
      // Both players apply the same relative turn. A new connection sees
      // the resulting absolute orientation in the table snapshot.
      final turn = CellRotated(
        GlobalVectorDefinition.fromLocal('', target),
        quarterTurns: -1,
      );
      final broadcasts = [
        for (final stream in [one, two])
          stream.firstWhere((event) => event is CellRotated),
      ];
      final rotated = world.stream.firstWhere(
        (state) => state.table.getCell(target).quarterTurns == 3,
      );
      sockets.first.add(turn.toJson().codeUnits);
      expect(await Future.wait(broadcasts), [turn, turn]);
      await rotated;
      final assigned = world.stream.firstWhere(
        (state) => state.getGameRoles(initialTwo.id!).contains('dealer'),
      );
      world.add(GameRolesChanged(initialTwo.id!, {'dealer'}));
      await assigned;
      final oldGuest = server.userManager.getUser(initialTwo.id!)!;
      final left = world.eventSystem.leave.first;
      await sockets.last.close();
      await left;
      final rejoined = await initial(await connect());
      expect(rejoined.table!.toMap(), world.state.table.toMap());
      expect(rejoined.table!.getCell(target).quarterTurns, 3);
      expect(world.state.getGameRoles(initialTwo.id!), isEmpty);
      expect(rejoined.gameRoleMembers?['dealer'] ?? <int>{}, isEmpty);
      expect(server.userManager.getUser(rejoined.id!), isNotNull);
      expect(server.userManager.getUser(initialTwo.id!), isNot(same(oldGuest)));
    },
  );
}
