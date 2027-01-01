import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

const players = [1, 2, 3, 4];

List<String?> handAt(GameTable table, int row) => [
  for (var i = 0; i < 13; i++)
    for (final card
        in table.getCell(VectorDefinition(i % 7, row + i ~/ 7)).objects)
      card.variation,
];

Future<void> playCard(ScriptGame game, int player) async {
  expect(game.round['turn'], player);
  final move = game.toolbars[player]!.boardHints!.moves!.first;
  await game.tap(move[0], move[1], player: player);
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('Whist deals private hands and pauses for every human seat', () async {
    final game = await cardGame('whist', ids: players);
    addTearDown(game.dispose);
    final hands = game.cards['hands'] as List;
    for (final player in players) {
      expect(handAt(game.tableFor(player), 3), hands[player - 1]);
    }
    await game.tap(0, 3, player: 2);
    expect(game.cards['trick'], isEmpty);
    await playCard(game, 1);
    final restored = await cardGame(
      'whist',
      ids: players,
      confirmSeats: true,
      saved: game.stored,
    );
    addTearDown(restored.dispose);
    expect(restored.cards, game.cards);
    for (final player in [2, 3, 4]) {
      expect(restored.cards['trick'], hasLength(player - 1));
      await playCard(restored, player);
    }
    expect(restored.cards['trick'], hasLength(4));
    await restored.action(1, 'next');
    expect(restored.cards['trick'], isEmpty);
    expect(restored.round['turn'], restored.cards['lead']);
  });

  test('Hearts passes stay private until all four players confirm', () async {
    final game = await cardGame('hearts', ids: players);
    addTearDown(game.dispose);
    final hands = game.cards['hands'] as List;
    for (final player in players) {
      expect(game.round['turn'], player);
      for (var i = 0; i < 3; i++) {
        await game.tap(i, 3, player: player);
      }
      for (final viewer in players) {
        final tray = game
            .tableFor(viewer)
            .getCell(const VectorDefinition(2, 1));
        if (viewer == player) {
          expect(tray.objects.single.variation, hands[player - 1].first);
        } else {
          expect(tray.objects, isEmpty);
        }
      }
      expect(game.cards['hands'], hands);
      await game.action(player, 'pass');
    }
    for (final viewer in players) {
      final received = (hands[(viewer + 2) % 4] as List).take(3);
      expect(handAt(game.tableFor(viewer), 3), containsAll(received));
      expect(game.noteFor(viewer), contains('Received'));
    }
    await playCard(game, game.round['turn'] as int);
    expect(game.cards['trick'], ['club-2']);
    final restored = await cardGame(
      'hearts',
      ids: players,
      confirmSeats: true,
      saved: game.stored,
    );
    addTearDown(restored.dispose);
    expect(restored.cards, game.cards);
  });

  test(
    'Spades waits for both humans before bidding or playing the CPU seats',
    () async {
      const ids = [1, 2];
      final game = await cardGame('spades', ids: ids);
      addTearDown(game.dispose);
      final before = game.cards;
      await game.action(2, 'bid');
      expect(game.cards, before);
      await game.action(1, 'bid');
      expect(game.cards['bids'], [before['offer'], -1, -1, -1]);
      expect(game.round['turn'], 2);
      final restored = await cardGame(
        'spades',
        ids: ids,
        confirmSeats: true,
        saved: game.stored,
      );
      addTearDown(restored.dispose);
      expect(restored.cards, game.cards);
      await restored.action(2, 'bid');
      expect(restored.cards['bids'], everyElement(isNonNegative));
      await playCard(restored, 1);
      expect(restored.cards['trick'], hasLength(1));
      await playCard(restored, 2);
      expect(restored.cards['trick'], hasLength(4));
    },
  );

  test(
    'Bridge shows the dummy after the lead and only declarer plays it',
    () async {
      final game = await cardGame('bridge', ids: players);
      addTearDown(game.dispose);
      final hands = game.cards['hands'] as List;
      await game.action(1, 'bid');
      for (final player in [2, 3, 4]) {
        expect(game.round['turn'], player);
        await game.action(player, 'pass');
      }
      for (final viewer in players) {
        expect(handAt(game.tableFor(viewer), 0), isEmpty);
        expect(handAt(game.tableFor(viewer), 5), hands[viewer - 1]);
      }
      await playCard(game, 2);
      for (final viewer in [1, 2, 4]) {
        expect(handAt(game.tableFor(viewer), 0), hands[2]);
      }
      expect(handAt(game.tableFor(3), 0), isEmpty);
      expect(game.noteFor(3), contains('You are dummy'));
      final before = game.cards;
      await game.tap(0, 5, player: 3);
      expect(game.cards, before);
      await playCard(game, 1);
      expect((game.cards['hands'] as List)[2], hasLength(12));
      expect((game.cards['hands'] as List)[0], hasLength(13));
      await playCard(game, 4);
      await playCard(game, 1);
      expect(game.cards['trick'], hasLength(4));
    },
  );
}
