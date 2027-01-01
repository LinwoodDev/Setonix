import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Euchre orders a suit, sits out the partner and plays five tricks',
    () async {
      final game = await cardGame('euchre');
      addTearDown(game.dispose);
      final up = game.cards['up'] as String;
      expect(game.cards['hands'], everyElement(hasLength(5)));
      await game.action(1, 'alone');
      await game.action(1, 'order');
      expect(game.cards['trump'], up.split('-').first);
      expect(game.cards['maker'], 1);
      expect(game.cards['alone'], isTrue);
      for (int i = 1; i <= 5; i++) {
        final move = game.toolbars[1]!.boardHints!.moves!.first;
        await game.tap(move[0], move[1]);
        expect(game.cards['trick'], hasLength(3));
        expect((game.cards['hands'] as List)[2], hasLength(5));
        expect(game.note, contains('won trick $i.'));
        if (i < 5) await game.action(1, 'next');
      }
      expect(game.cards['scores'], isNot([0, 0]));
      await game.action(1, 'continue');
      expect(game.cards['number'], 2);
      expect(game.note, contains('Dealer South'));
    },
  );

  test(
    'Euchre dealer discards after pickup and cannot pass in the second round',
    () async {
      final game = await cardGame('euchre');
      addTearDown(game.dispose);
      final state = game.cards
        ..addAll({
          'number': 2,
          'lead': 2,
          'scores': [0, 1],
        });
      final dealer = await cardGame('euchre', state: state);
      addTearDown(dealer.dispose);
      await dealer.action(1, 'order');
      expect(dealer.cards['phase'], 'discard');
      expect((dealer.cards['hands'] as List).first, hasLength(6));
      final saved = await cardGame('euchre', saved: dealer.stored);
      addTearDown(saved.dispose);
      await saved.tap(5, 3);
      expect(saved.cards['phase'], 'play');
      expect((saved.cards['hands'] as List).first, hasLength(5));

      final stuck = await cardGame(
        'euchre',
        state: {...state, 'phase': 'name'},
      );
      addTearDown(stuck.dispose);
      await stuck.action(1, 'pass');
      expect(stuck.cards['phase'], 'name');
      await stuck.tap(1, 1);
      expect(stuck.cards['maker'], 1);
      expect(stuck.cards['phase'], 'play');
      expect(
        stuck.cards['trump'],
        isNot((state['up'] as String).split('-').first),
      );
    },
  );

  test('Euchre left bower must follow trump and outranks its ace', () async {
    final game = await cardGame(
      'euchre',
      state: {
        'number': 1,
        'scores': [0, 0],
        'taken': [2, 1],
        'phase': 'play',
        'maker': 2,
        'trump': 'heart',
        'alone': false,
        'lead': 4,
        'hands': [
          ['diamond-jack', 'diamond-ace'],
          ['club-9', 'club-10'],
          ['spade-9', 'spade-10'],
          ['diamond-10'],
        ],
        'trick': ['heart-ace'],
      },
    );
    addTearDown(game.dispose);
    final hints = game.toolbars[1]!.boardHints!;
    expect(hints.canDrag(const VectorDefinition(0, 3), 0), isTrue);
    expect(hints.canDrag(const VectorDefinition(1, 3), 0), isFalse);
    final before = game.cards;
    await game.tap(1, 3);
    expect(game.cards, before);
    await game.move(0, 3, 3, 2);
    expect(game.note, contains('South won trick 4.'));
    await game.action(1, 'next');
    await game.tap(0, 3);
    expect(game.cards['scores'], [2, 0]);
  });

  test(
    'Euchre right bower beats the left for a four-point solo sweep',
    () async {
      final game = await cardGame(
        'euchre',
        state: {
          'number': 7,
          'scores': [6, 0],
          'taken': [4, 0],
          'phase': 'play',
          'maker': 1,
          'trump': 'heart',
          'alone': true,
          'lead': 2,
          'hands': [
            ['heart-jack'],
            [],
            ['club-ace', 'spade-9', 'diamond-9', 'heart-9', 'club-queen'],
            [],
          ],
          'trick': ['diamond-jack', 'heart-ace'],
        },
      );
      addTearDown(game.dispose);
      await game.tap(0, 3);
      expect(game.cards['scores'], [10, 0]);
      expect(game.note, contains('You & North win!'));
      final resumed = await cardGame('euchre', saved: game.stored);
      addTearDown(resumed.dispose);
      await resumed.action(1, 'continue');
      expect(resumed.cards, game.cards);
    },
  );

  test(
    'Euchre bots can bid and finish a match through dealer rotations',
    () async {
      final game = await cardGame('euchre');
      addTearDown(game.dispose);
      // At most 19 deals, with 5 plays, 4 trick reviews and up to 3 bidding
      // and discard actions per deal.
      for (var turn = 0; turn < 19 * 13; turn++) {
        final toolbar = game.toolbars[1]!;
        final actions = toolbar.actions.map((action) => action.id);
        final moves = toolbar.boardHints!.moves!;
        if (actions.contains('pass')) {
          await game.action(1, 'pass');
        } else if (game.cards['phase'] == 'name') {
          await game.tap(1, 1);
        } else if (game.cards['phase'] == 'discard') {
          await game.tap(0, 3);
        } else if (moves.isNotEmpty) {
          await game.tap(moves.first[0], moves.first[1]);
        } else if (actions.contains('next')) {
          await game.action(1, 'next');
        } else if (actions.contains('continue')) {
          await game.action(1, 'continue');
        } else {
          expect(game.cards['scores'], contains(greaterThanOrEqualTo(10)));
          expect(game.note, contains('win!'));
          return;
        }
      }
      fail('The match did not finish in 19 deals.');
    },
  );
}
