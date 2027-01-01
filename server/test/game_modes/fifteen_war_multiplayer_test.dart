import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Fifteen alternates picks and shows each player their own row',
    () async {
      var game = await cardGame('fifteen', ids: [1, 2]);
      addTearDown(game.dispose);
      final pool = game.cards['pool'] as List;
      Future<void> pick(int id, String rank) async {
        final i = pool.indexOf('heart-$rank');
        await game.tap(1 + i % 3, 1 + i ~/ 3, player: id);
      }

      final initial = game.cards;
      await pick(2, 'ace');
      expect(game.cards, initial);
      await pick(1, 'ace');
      expect(game.cards['bot'], isEmpty);
      expect(game.round['turn'], 2);
      game = await cardGame(
        'fifteen',
        confirmSeats: true,
        saved: game.stored,
        ids: [1, 2],
      );
      addTearDown(game.dispose);
      expect(game.round['turn'], 2);
      await pick(1, '4');
      expect(game.cards['hand'], ['heart-ace']);
      await pick(2, '4');
      const bottom = VectorDefinition(0, 4);
      expect(
        game.tableFor(1).getCell(bottom).objects.single.variation,
        'heart-ace',
      );
      expect(
        game.tableFor(2).getCell(bottom).objects.single.variation,
        'heart-4',
      );
      await pick(1, '2');
      await pick(2, '5');
      await pick(1, '3');
      await pick(2, '6');
      expect(game.noteFor(2), contains('You made 15!'));
      expect(game.note, contains('Your opponent made 15.'));
      final dialogs = game.state.dialogs;
      expect(dialogs, hasLength(2));
      final winner = dialogs.singleWhere((d) => d.title.contains('You win!'));
      final host = dialogs.singleWhere(
        (d) => d.title.contains('Your opponent'),
      );
      expect(winner.metrics['Points'], '15');
      expect(winner.metrics['Moves'], '6');
      expect(winner.metrics['Time'], host.metrics['Time']);
      expect(winner.actions!.single.id, 'view');
      expect(host.actions!.last.id, 'new_deal');
      await game.event(
        DialogCloseRequest(winner.id, GameDialogValue(const {}, 'new_deal')),
        2,
      );
      expect(game.state.dialogs.single.id, host.id);
      expect(game.cards['bot'], hasLength(3));
      final end = game.cards;
      await pick(1, '7');
      expect(game.cards, end);
    },
  );

  test(
    'War pauses between flips and resumes with the unrevealed pile',
    () async {
      final game = await cardGame('war', ids: [1, 2]);
      addTearDown(game.dispose);
      final start = game.cards;
      await game.action(2, 'flip');
      await game.action(1, 'fast');
      expect(game.cards, start);
      await game.tap(0, 0);
      expect(game.round['turn'], 2);
      expect(game.cards['battles'], 0);
      final pending = game.cards;
      await game.action(1, 'flip');
      expect(game.cards, pending);
      final resumed = await cardGame(
        'war',
        confirmSeats: true,
        saved: game.stored,
        ids: [1, 2],
      );
      addTearDown(resumed.dispose);
      expect(resumed.round['turn'], 2);
      for (final player in [1, 2]) {
        final board = resumed.tableFor(player);
        final revealed = board.cells.values
            .expand((cell) => cell.objects)
            .map((card) => card.variation)
            .nonNulls;
        expect(revealed, [start['hand'].first]);
        final pile = board.getCell(VectorDefinition.zero).objects.single;
        expect(pile.hidden, isTrue);
        expect(pile.variation, isNull);
      }
      await resumed.move(0, 0, 1, 0, player: 2);
      expect(resumed.round['turn'], 1);
      expect(resumed.cards['battles'], 1);
      expect(resumed.cards['left'], start['hand'].first);
      expect(resumed.cards['right'], start['bot'].first);
    },
  );

  test('War waits for both last cards before awarding a tied pot', () async {
    const last = ['heart-king', 'spade-ace', 'club-6', 'diamond-6'];
    final game = await cardGame(
      'war',
      confirmSeats: true,
      ids: [1, 2],
      saved: {
        'cards': {
          'version': 1,
          'game': 'War',
          'humans': 2,
          'scores': {},
          'variant': 'classic',
          'state': {
            'hand': [last[0]],
            'bot': [last[1]],
            'pot': [
              for (final suit in ['heart', 'diamond', 'club', 'spade'])
                for (final rank in [
                  'ace',
                  for (var i = 2; i <= 10; i++) '$i',
                  'jack',
                  'queen',
                  'king',
                ])
                  if (!last.contains('$suit-$rank')) '$suit-$rank',
              ...last.skip(2),
            ],
            'left': last[2],
            'right': last[3],
            'battles': 7,
            'prize': 0,
          },
        },
      },
    );
    addTearDown(game.dispose);
    await game.action(1, 'flip');
    expect(game.round['turn'], 2);
    expect(game.noteFor(2), contains('Pot 51'));
    await game.action(2, 'flip');
    expect(game.noteFor(2), contains('You won all 52 cards!'));
    expect(game.note, contains('Your opponent won all 52 cards.'));
    expect(game.cards['bot'], hasLength(52));
    expect(game.cards['pot'], isEmpty);
  });
}
