import 'dart:async';
import 'dart:io';

import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

void main() {
  test(
    'Whist sends separate hands to two players and none to spectators',
    () async {
      final root = await Directory.systemTemp.createTemp('setonix-whist-');
      addTearDown(() => root.delete(recursive: true));
      final packs = await Directory('${root.path}/packs').create();
      await File('packs/core.stnx').copy('${packs.path}/core.stnx');
      Future<SetonixServer> load() => SetonixServer.load(
        rootPath: root.path,
        argsConfig: const SetonixConfig(
          host: '127.0.0.1',
          port: 0,
          autosave: false,
          accountRequired: false,
          gameMode: 'core:whist',
        ),
      );
      var server = await load();
      final peers = <_Peer>[];
      Future<void> stop() async {
        await server.close();
        for (final peer in peers) {
          await peer.events.cancel();
          await peer.socket.close();
        }
        peers.clear();
      }

      addTearDown(stop);
      await server.init();

      Future<_Peer> connect({bool spectator = false, int cards = 14}) async {
        final uri = addSetonixProtocolVersion(
          server.address!.replace(scheme: 'ws'),
        );
        final peer = _Peer(await WebSocket.connect(uri.toString()), spectator);
        peers.add(peer);
        final snapshot = await peer.readUntil<WorldInitialized>();
        expect(snapshot.table!.cells, hasLength(cards));
        return peer;
      }

      // Chat on the same connection confirms that all preceding input has
      // been processed, including requests that should produce no update.
      Future<void> sync(_Peer from, String label) async {
        from.send(MessageRequest(label));
        for (final peer in peers) {
          expect((await peer.readUntil<MessageSent>()).message, label);
        }
      }

      final south = await connect();
      final west = await connect();
      await sync(west, 'joined');
      expect(south.actions, contains('players'));
      expect(west.actions, isEmpty);
      expect(west.view, isNull);

      south.send(ToolbarActionRequest('players'));
      final dialog = (await south.readUntil<DialogOpened>()).dialog;
      expect(dialog.actions!.map((choice) => choice.id), contains('bots_2'));
      south.send(
        DialogCloseRequest(dialog.id, GameDialogValue(const {}, 'bots_2')),
      );
      await sync(south, 'dealt');
      final first = south.hand;
      final second = west.hand;
      expect(first, hasLength(13));
      expect(second, hasLength(13));
      expect({...first, ...second}, hasLength(26));
      expect(south.moves, hasLength(13));
      expect(west.moves, isEmpty);
      expect(south.note, contains('Your turn'));
      expect(west.note, contains('Seat 1 to play'));
      for (final player in [south, west]) {
        expect(player.note, contains('2/2 humans · 2 bots'));
        expect(
          player.note,
          contains('Your seat · ${player == south ? 'South' : 'West'}'),
        );
      }

      final guest = await connect(spectator: true);
      await sync(guest, 'watching');
      expect(guest.note, contains('Spectating'));
      expect(guest.actions, isEmpty);
      expect(guest.moves, isEmpty);
      expect(guest.view, isNull);

      final move = south.moves.first;
      final source = VectorDefinition(move[0], move[1]);
      final destination = VectorDefinition(move[3], move[4]);
      final lead = south.card(source);
      guest.send(CellSwitched(source));
      await sync(guest, 'spectator cannot lead');
      west.send(CellSwitched(source));
      await sync(west, 'west must wait');
      expect(south.hand, first);
      expect(west.hand, second);

      south.send(ObjectsMoved('', [move[2]], source, destination));
      await sync(south, 'south led');
      expect(south.hand, first.where((card) => card != lead));
      expect(west.hand, second);
      for (final player in [south, west]) {
        expect(player.card(destination), lead);
      }
      expect(south.moves, isEmpty);
      expect(west.note, contains('Your turn'));
      final reply = west.moves.first;
      final from = VectorDefinition(reply[0], reply[1]);
      final response = west.card(from);
      west.send(CellSwitched(from));
      await sync(west, 'trick complete');
      expect(west.hand, second.where((card) => card != response));
      expect(south.actions, contains('next'));
      for (final player in [south, west]) {
        expect(player.note, contains('wins trick 1'));
        expect(player.card(VectorDefinition(reply[3], reply[4])), response);
        expect(player.moves, isEmpty);
      }
      expect(guest.note, contains('Spectating'));
      expect(guest.actions, isEmpty);

      // Reusing the same channel numbers after a server restart must not
      // send the saved hands before the host verifies the current seats.
      final hands = [south.hand, west.hand];
      await stop();
      server = await load();
      await server.init();
      final host = await connect(cards: 17);
      final partner = await connect(cards: 17);
      await sync(partner, 'rejoined');
      for (final peer in peers) {
        expect(peer.receivedHand, isFalse);
        expect(peer.moves, isEmpty);
      }
      expect(host.actions, contains('confirm_seats'));
      expect(partner.actions, isEmpty);
      host.send(ToolbarActionRequest('confirm_seats'));
      final review = (await host.readUntil<DialogOpened>()).dialog;
      expect(review.title, contains('Seat 1 · Player ${host.id}'));
      expect(review.title, contains('Seat 2 · Player ${partner.id}'));
      host.send(
        DialogCloseRequest(review.id, GameDialogValue(const {}, 'resume')),
      );
      await sync(host, 'approved');
      expect(host.hand, hands.first);
      expect(partner.hand, hands.last);
      expect(host.actions, contains('next'));
      expect(partner.note, contains('wins trick 1'));
    },
  );
}

class _Peer {
  final WebSocket socket;
  final StreamIterator<WorldEvent> events;
  final bool spectator;
  GameToolbar toolbar = const GameToolbar();
  String note = '';
  late int id;
  bool receivedHand = false;

  _Peer(this.socket, this.spectator)
    : events = StreamIterator(
        socket.map(
          (raw) => WorldEventMapper.fromJson(
            raw is String ? raw : String.fromCharCodes(raw as List<int>),
          ),
        ),
      );

  GameTable? get view => toolbar.boardHints?.view;
  Iterable<String> get actions => toolbar.actions.map((action) => action.id);
  List<List<int>> get moves => toolbar.boardHints!.moves!;
  String card(VectorDefinition at) =>
      view!.getCell(at).objects.single.variation!;
  List<String> get hand => [
    for (var i = 0; i < 13; i++)
      for (final card
          in view!.getCell(VectorDefinition(i % 7, 3 + i ~/ 7)).objects)
        card.variation!,
  ];

  void send(ClientWorldEvent request) =>
      socket.add(encodeNetworkEvent(request).codeUnits);

  void _expectBacks(Iterable<GameObject> cards) {
    for (final card in cards) {
      expect(card.hidden, isTrue);
      expect(card.variation, isNull);
    }
  }

  Future<T> readUntil<T extends WorldEvent>() async {
    while (await events.moveNext()) {
      final event = events.current;
      switch (event) {
        case WorldInitialized():
          id = event.id!;
          expect(event.info!.gameMode.toString(), 'core:whist');
          final objects = event.table!.cells.values.expand(
            (cell) => cell.objects,
          );
          expect(objects, isNotEmpty);
          _expectBacks(objects);
        case ObjectsChanged():
          _expectBacks(event.objects);
        case ObjectsSpawned():
          _expectBacks(event.objects.values.expand((cards) => cards));
        case ToolbarUpdated():
          toolbar = event.toolbar;
          if (view != null) receivedHand = true;
          if (spectator) expect(view, isNull);
        case NoteChanged():
          expect(event.name, 'Whist');
          note = event.content;
          if (spectator) expect(note, isNot(contains('Your seat')));
        default:
      }
      if (event is T) return event;
    }
    fail('The server closed the connection before sending $T.');
  }
}
