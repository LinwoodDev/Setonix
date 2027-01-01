import 'dart:convert';
import 'dart:io';

import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the server keeps hidden faces out of snapshots and card updates',
    () async {
      final directory = await Directory.systemTemp.createTemp('setonix-cards-');
      final server = await SetonixServer.load(
        rootPath: directory.path,
        argsConfig: const SetonixConfig(
          host: '127.0.0.1',
          port: 0,
          autosave: false,
          accountRequired: false,
        ),
      );
      addTearDown(() async {
        await server.close();
        await directory.delete(recursive: true);
      });
      await server.init();
      final world = server.defaultWorld;
      final cell = GlobalVectorDefinition('', 0, 0);
      final asset = ItemLocation('core', 'cards');
      final cards = [
        GameObject(asset, hidden: true, variation: 'heart-ace'),
        GameObject(asset, variation: 'club-7'),
      ];
      await world.sendAndApply(ObjectsChanged(cell, cards), kAnyChannel);
      final uri = addSetonixProtocolVersion(
        server.address!.replace(scheme: 'ws'),
      );
      final socket = await WebSocket.connect(uri.toString());
      addTearDown(socket.close);
      final events = socket
          .map(
            (raw) => WorldEventMapper.fromJson(
              raw is String ? raw : utf8.decode(raw as List<int>),
            ),
          )
          .asBroadcastStream();
      Future<T> next<T extends WorldEvent>() async =>
          await events.firstWhere((event) => event is T) as T;

      void expectProtected(List<GameObject> objects) {
        expect(objects.first.hidden, isTrue);
        expect(objects.first.variation, isNull);
        expect(objects.last.variation, 'club-7');
        expect(
          world.state.table.getCell(cell.position).objects.first.variation,
          'heart-ace',
        );
      }

      final joined = await next<WorldInitialized>();
      expectProtected(joined.table!.getCell(cell.position).objects);

      final replaced = next<ObjectsChanged>();
      await world.sendAndApply(ObjectsChanged(cell, cards), kAnyChannel);
      expectProtected((await replaced).objects);

      final spawned = next<ObjectsSpawned>();
      await world.sendAndApply(
        ObjectsSpawned.single(GlobalVectorDefinition('', 1, 0), cards),
        kAnyChannel,
      );
      expectProtected((await spawned).objects.values.single);

      // A replacement table, for instance on a mode change, can still include
      // the original faces even though the join snapshot was already filtered.
      final reset = next<WorldInitialized>();
      await world.sendEvent(
        WorldInitialized(table: world.state.table),
        target: joined.id!,
      );
      expectProtected((await reset).table!.getCell(cell.position).objects);
    },
  );
}
