import 'dart:async';
import 'dart:io';

import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

void main() {
  test(
    'Higher or Lower passes the turn and updates scores on both clients',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'setonix-higher-lower-',
      );
      addTearDown(() => root.delete(recursive: true));
      final packs = await Directory('${root.path}/packs').create();
      await File('packs/core.stnx').copy('${packs.path}/core.stnx');
      final server = await SetonixServer.load(
        rootPath: root.path,
        argsConfig: const SetonixConfig(
          host: '127.0.0.1',
          port: 0,
          autosave: false,
          accountRequired: false,
          gameMode: 'core:higher_lower',
        ),
      );
      final players = <_Player>[];
      addTearDown(() async {
        await server.close();
        for (final player in players) {
          await player.events.cancel();
          await player.socket.close();
        }
      });
      await server.init();
      final uri = addSetonixProtocolVersion(
        server.address!.replace(scheme: 'ws'),
      );
      for (var i = 0; i < 2; i++) {
        final player = _Player(await WebSocket.connect(uri.toString()));
        players.add(player);
        await player.readUntil<WorldInitialized>();
      }
      final [one, two] = players;

      // Both clients receive this message after the second request has run.
      // No timer is needed to check that an out-of-turn guess was ignored.
      two.send(ToolbarActionRequest('higher'));
      const ready = 'Bereit – 🂡';
      two.send(MessageRequest(ready));
      for (final player in players) {
        expect((await player.readUntil<MessageSent>()).message, ready);
        expect(player.actions, player == one ? contains('higher') : isEmpty);
        expect(player.note, contains('Player ${one.id} to play'));
        expect(player.note, contains('51 left'));
        expect(player.current, one.current);
      }

      for (final (turn, active) in players.indexed) {
        final next = players[1 - turn];
        final before = active.current;
        final higher = turn == 0;
        active.send(ToolbarActionRequest(higher ? 'higher' : 'lower'));
        for (final player in players) {
          await player.readUntil<NoteChanged>();
          expect(player.current, isNot(before));
          expect(player.current, one.current);
          expect(player.actions, player == next ? contains('lower') : isEmpty);
          expect(player.note, contains('Player ${next.id} to play'));
          expect(player.note, contains('${50 - turn} left'));
        }
        final delta = _rank(one.current) - _rank(before);
        if (delta != 0 && (delta > 0) == higher) active.score++;
        expect(one.note, two.note);
        expect(one.note, matches(RegExp(r'[♥♦♣♠] → (10|[2-9AJQK])[♥♦♣♠]')));
        for (final player in players) {
          expect(one.note, contains('Player ${player.id} · ${player.score}'));
        }
      }

      // The next turn belongs to the first client. The other player can
      // continue the same deal immediately after that client leaves.
      await one.socket.close();
      await two.readUntil<ToolbarUpdated>();
      expect(two.actions, contains('higher'));
      await two.readUntil<NoteChanged>();
      expect(two.note, isNot(contains('Player ${one.id}')));
      two.send(ToolbarActionRequest('higher'));
      await two.readUntil<NoteChanged>();
      expect(two.note, contains('48 left'));
    },
  );
}

int _rank(String card) => switch (card.split('-').last) {
  'ace' => 14,
  'king' => 13,
  'queen' => 12,
  'jack' => 11,
  final number => int.parse(number),
};

class _Player {
  final WebSocket socket;
  final StreamIterator<WorldEvent> events;
  late int id;
  late String current;
  late String note;
  late Iterable<String> actions;
  int score = 0;

  _Player(this.socket)
    : events = StreamIterator(
        socket.map(
          (raw) => WorldEventMapper.fromJson(
            raw is String ? raw : String.fromCharCodes(raw as List<int>),
          ),
        ),
      );

  void send(ClientWorldEvent request) =>
      socket.add(encodeNetworkEvent(request).codeUnits);

  Future<T> readUntil<T extends WorldEvent>() async {
    while (await events.moveNext()) {
      final event = events.current;
      switch (event) {
        case WorldInitialized():
          id = event.id!;
          expect(event.info!.gameMode.toString(), 'core:higher_lower');
          final stock = event.table!
              .getCell(const VectorDefinition(2, 0))
              .objects
              .single;
          expect(stock.hidden, isTrue);
          expect(stock.variation, isNull);
          current = event.table!
              .getCell(const VectorDefinition(1, 0))
              .objects
              .single
              .variation!;
        case ToolbarUpdated():
          actions = event.toolbar.actions.map((action) => action.id);
        case NoteChanged():
          expect(event.name, 'Higher or Lower');
          note = event.content;
        case ObjectsChanged() when event.cell.x == 1:
          current = event.objects.single.variation!;
        default:
      }
      if (event is T) return event;
    }
    fail('The server closed the game before sending the expected update.');
  }
}
