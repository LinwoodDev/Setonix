import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Hearts passes exactly three cards and forces the two of clubs',
    () async {
      final game = await cardGame('hearts');
      addTearDown(game.dispose);
      final initial = game.cards['hands'] as List;
      await game.tap(0, 3);
      await game.tap(1, 3);
      await game.action(1, 'pass');
      expect(game.cards['hands'], initial);
      await game.tap(0, 3);
      await game.tap(2, 3);
      await game.tap(3, 3);
      final passed = game.cards['selected'] as List;
      expect(passed, (initial.first as List).sublist(1, 4));
      final restored = await cardGame('hearts', saved: game.stored);
      addTearDown(restored.dispose);
      await restored.action(1, 'pass');
      final state = restored.cards;
      expect(state['selected'], isNull);
      final received = (state['receipts'] as List).first as List;
      expect(received, hasLength(3));
      expect((initial.last as List), containsAll(received));
      final hands = state['hands'] as List;
      final trick = state['trick'] as List;
      final west = <dynamic>[...hands[1]];
      if (state['lead'] == 2) west.add(trick.first);
      expect(west, containsAll(passed));
      if (trick.isEmpty) {
        final index = (hands.first as List).indexOf('club-2');
        expect(index, isNonNegative);
        expect(restored.toolbars[1]!.boardHints!.moves, hasLength(1));
        await restored.tap(index % 7, 3 + index ~/ 7);
      }
      expect((restored.cards['trick'] as List).first, 'club-2');
    },
  );

  test('Hearts blocks early leads and breaks hearts on a discard', () async {
    final game = await cardGame(
      'hearts',
      state: {
        'hands': [
          ['heart-ace', 'diamond-ace', 'heart-2', 'heart-3'],
          ['heart-4', 'heart-5', 'heart-6', 'heart-7'],
          ['diamond-3', 'heart-8', 'heart-9', 'heart-10'],
          ['diamond-5', 'heart-jack', 'heart-queen', 'heart-king'],
        ],
        'lead': 1,
        'trick': [],
        'number': 2,
        'points': [13, 0, 0, 0],
        'scores': [0, 9, 8, 9],
        'broken': false,
      },
    );
    addTearDown(game.dispose);
    final before = game.cards;
    await game.tap(0, 3);
    expect(game.cards, before);
    await game.tap(1, 3);
    expect(game.cards['broken'], isTrue);
    expect(game.cards['points'], [14, 0, 0, 0]);
    await game.action(1, 'next');
    expect(
      game.toolbars[1]!.boardHints!.canDrag(const VectorDefinition(0, 3), 0),
      isTrue,
    );
  });

  test(
    'Shooting the moon can end a Hearts match or advance to a hold deal',
    () async {
      final game = await cardGame(
        'hearts',
        state: {
          'hands': [
            ['heart-ace'],
            ['club-10'],
            ['club-7'],
            ['club-9'],
          ],
          'lead': 1,
          'trick': [],
          'number': 3,
          'points': [25, 0, 0, 0],
          'scores': [0, 26, 13, 13],
          'broken': true,
        },
      );
      addTearDown(game.dispose);
      final saved = game.stored;
      await game.tap(0, 3);
      expect(game.cards['scores'], [0, 52, 39, 39]);
      expect(game.note, contains('shot the moon'));
      await game.action(1, 'continue');
      expect(game.cards['number'], 4);
      expect(game.cards['selected'], isNull);
      expect(game.cards['points'], [0, 0, 0, 0]);
      final state = saved['cards']['state'] as Map<String, dynamic>;
      state['scores'] = [0, 74, 15, 15];
      final match = await cardGame('hearts', saved: saved);
      addTearDown(match.dispose);
      await match.tap(0, 3);
      expect(match.cards['scores'], [0, 100, 41, 41]);
      expect(match.note, contains('South wins'));
      await match.action(1, 'continue');
      expect(match.cards['number'], 3);
    },
  );

  test(
    'Spades locks the hand before bidding, then restricts the first lead',
    () async {
      final game = await cardGame('spades');
      addTearDown(game.dispose);
      final before = game.cards;
      await game.tap(0, 3);
      expect(game.cards, before);
      for (var i = 0; i < (before['offer'] as int); i++) {
        await game.action(1, 'minus');
      }
      await game.action(1, 'bid');
      expect((game.cards['bids'] as List).first, 0);
      expect(game.cards['bids'], everyElement(isNonNegative));
      expect(game.cards['offer'], isNull);
      final hand = (game.cards['hands'] as List).first as List;
      final hints = game.toolbars[1]!.boardHints!;
      for (var i = 0; i < hand.length; i++) {
        expect(
          hints.canDrag(VectorDefinition(i % 7, 3 + i ~/ 7), 0),
          !hand[i].startsWith('spade-'),
        );
      }
    },
  );

  test('Spades settles a set contract and the tenth bag only once', () async {
    final game = await cardGame(
      'spades',
      state: {
        'hands': [
          ['club-queen', 'spade-2'],
          ['club-3', 'diamond-3'],
          ['club-4', 'diamond-4'],
          ['club-5', 'diamond-5'],
        ],
        'lead': 1,
        'trump': 'spade',
        'trick': [],
        'number': 1,
        'taken': [3, 3, 2, 3],
        'bids': [4, 3, 2, 4],
        'scores': [9, 0],
        'bags': [9, 0],
        'broken': false,
      },
    );
    addTearDown(game.dispose);
    await game.move(0, 3, 3, 2);
    await game.action(1, 'next');
    await game.tap(0, 3);
    expect(game.cards['taken'], [5, 3, 2, 3]);
    expect(game.cards['bags'], [0, 0]);
    expect(game.cards['scores'], [-30, -70]);
    final restored = await cardGame('spades', saved: game.stored);
    addTearDown(restored.dispose);
    await restored.action(1, 'continue');
    expect(restored.cards['scores'], [-30, -70]);
    expect(restored.cards['number'], 2);
    expect(restored.cards['lead'], 2);
  });

  test(
    'A nil bid scores separately and its tricks cannot cover a partner',
    () async {
      for (final success in [true, false]) {
        final game = await cardGame(
          'spades',
          state: {
            'hands': [
              [success ? 'spade-2' : 'spade-ace'],
              ['club-4'],
              ['spade-3'],
              ['diamond-5'],
            ],
            'lead': 1,
            'trump': 'spade',
            'trick': [],
            'number': 5,
            'taken': [0, 3, 5, 4],
            'bids': [0, 3, 6, 3],
            'scores': [340, 0],
            'bags': [0, 0],
            'broken': true,
          },
        );
        addTearDown(game.dispose);
        await game.tap(0, 3);
        expect(game.cards['scores'], [success ? 500 : 181, 61]);
        expect(game.cards['bags'], [success ? 0 : 1, 1]);
        if (success) expect(game.note, contains('You and North win'));
      }
    },
  );
}
