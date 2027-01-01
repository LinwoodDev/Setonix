import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

List<String> suit(String name) => [
  '$name-ace',
  for (var rank = 2; rank <= 10; rank++) '$name-$rank',
  '$name-jack',
  '$name-queen',
  '$name-king',
];

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Whist requires following suit and awards the last trump trick',
    () async {
      final game = await cardGame(
        'whist',
        state: {
          'hands': [
            ['heart-2', 'spade-2'],
            ['club-ace'],
            ['club-9'],
            ['club-king'],
          ],
          'trump': 'spade',
          'lead': 2,
          'trick': ['heart-queen', 'heart-king', 'heart-ace'],
          'won': 6,
        },
      );
      addTearDown(game.dispose);
      final hints = game.toolbars[1]!.boardHints!;
      expect(hints.canDrag(const VectorDefinition(0, 3), 0), isTrue);
      expect(hints.canDrag(const VectorDefinition(1, 3), 0), isFalse);
      final before = game.cards;
      await game.tap(1, 3);
      await game.move(1, 3, 3, 2);
      await game.action(1, 'next');
      expect(game.cards, before);

      await game.move(0, 3, 3, 2);
      expect(game.note, contains('East wins trick 12'));
      expect(game.cards['won'], 6);
      final restored = await cardGame('whist', saved: game.stored);
      addTearDown(restored.dispose);
      await restored.action(1, 'next');
      expect(restored.cards['lead'], 4);
      expect(restored.cards['trick'], ['club-king']);
      await restored.tap(0, 3);
      expect(restored.cards['won'], 7);
      expect(restored.note, contains('You and North win the deal'));
      expect(restored.cards['hands'], everyElement(isEmpty));
      expect(restored.toolbars[1]!.boardHints!.moves, isEmpty);
    },
  );

  test(
    'Sevens requires the diamond seven and permits only adjacent ranks',
    () async {
      final game = await cardGame(
        'sevens',
        state: {
          'hands': [
            suit('diamond'),
            suit('club'),
            suit('heart'),
            suit('spade'),
          ],
          'runs': [[], [], [], []],
        },
      );
      addTearDown(game.dispose);
      final before = game.cards;
      await game.tap(5, 3);
      await game.move(6, 3, 5, 0);
      await game.action(1, 'pass');
      expect(game.cards, before);
      await game.move(6, 3, 1, 0);
      expect(game.cards['runs'], [
        ['diamond-7'],
        ['club-7'],
        ['heart-7'],
        ['spade-7'],
      ]);
      final open = game.cards;
      await game.tap(4, 3);
      expect(game.cards, open);
      await game.tap(5, 3);
      expect((game.cards['runs'] as List).first, ['diamond-6', 'diamond-7']);
    },
  );

  test(
    'Sevens allows a blocked hand to pass and stops at the first win',
    () async {
      final game = await cardGame(
        'sevens',
        state: {
          'hands': [
            ['club-ace'],
            ['club-4'],
            ['club-2'],
            ['club-3'],
          ],
          'runs': [
            suit('diamond'),
            suit('club').sublist(4),
            suit('heart'),
            suit('spade'),
          ],
        },
      );
      addTearDown(game.dispose);
      expect(game.toolbars[1]!.actions.map((a) => a.id), contains('pass'));
      await game.action(1, 'pass');
      expect(game.note, contains('CPU 1 wins.'));
      expect((game.cards['runs'] as List)[1], suit('club').sublist(3));
      final finished = game.cards;
      await game.action(1, 'pass');
      expect(game.cards, finished);
    },
  );
}
