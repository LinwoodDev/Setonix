import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('Golf plays exposed cards only and undo reopens a win', () async {
    final game = await cardGame(
      'golf',
      state: {
        'columns': [
          ['heart-2', 'club-ace'],
          for (var i = 0; i < 6; i++) [],
        ],
        'stock': ['spade-2'],
        'waste': 'spade-ace',
      },
    );
    addTearDown(game.dispose);
    final start = game.cards;
    await game.move(0, 0, 3, 5);
    expect(game.cards, start);
    await game.action(1, 'draw');
    expect(game.cards['waste'], 'spade-2');
    await game.tap(0, 1);
    expect(game.cards['waste'], 'club-ace');
    final lastCard = game.cards;
    await game.move(0, 0, 3, 5);
    expect(game.note, contains('cleared all seven'));
    await game.action(1, 'undo');
    expect(game.cards, lastCard);
    expect(game.note, isNot(contains('cleared all seven')));
  });

  test('Golf stops at ace and king without wrapping', () async {
    final game = await cardGame(
      'golf',
      state: {
        'columns': [
          ['heart-king'],
          for (var i = 0; i < 6; i++) [],
        ],
        'stock': [],
        'waste': 'spade-ace',
      },
    );
    addTearDown(game.dispose);
    expect(game.note, contains('Your score is 1'));
    await game.tap(0, 0);
    expect(game.cards['waste'], 'spade-ace');
  });

  test('Pyramid uncovers cards in the pyramid and on the waste', () async {
    final game = await cardGame(
      'pyramid',
      state: {
        'rows': [
          ['heart-king'],
          ['heart-ace', 'heart-queen'],
          for (var n = 3; n <= 7; n++) List.filled(n, false),
        ],
        'stock': ['club-ace'],
        'waste': ['club-queen'],
      },
    );
    addTearDown(game.dispose);
    final start = game.cards;
    await game.tap(6, 0);
    expect(game.cards, start);
    await game.tap(4, 7);
    await game.move(8, 7, 5, 1);
    expect(game.cards['waste'], ['club-queen', 'club-ace']);
    await game.move(8, 7, 7, 1);
    expect(game.cards['waste'], ['club-queen']);
    await game.tap(5, 1);
    await game.tap(8, 7);
    expect(game.cards['waste'], isEmpty);
    await game.tap(6, 0);
    expect(game.note, contains('cleared the pyramid'));
  });

  test(
    'Elevens switches selection groups and undoes only completed moves',
    () async {
      final game = await cardGame(
        'elevens',
        state: {
          'cards': [
            'heart-ace',
            'spade-10',
            'club-king',
            'heart-jack',
            'diamond-queen',
            false,
            false,
            false,
            false,
          ],
          'stock': [],
          'selected': [],
        },
      );
      addTearDown(game.dispose);
      String? marker(int x, int y) =>
          game.toolbars[1]!.boardHints!.markerAt(VectorDefinition(x, y));
      final original = game.cards;
      await game.tap(2, 0);
      expect(marker(2, 0), 'selection');
      await game.tap(0, 0);
      expect(marker(2, 0), isNull);
      expect(marker(0, 0), 'selection');
      expect(game.note, isNot(contains('Selected')));
      await game.tap(1, 0);
      expect(marker(0, 0), isNull);
      await game.tap(2, 0);
      await game.tap(0, 1);
      await game.action(1, 'undo');
      expect(game.cards, original);
      expect(game.toolbars[1]!.boardHints!.markers, isEmpty);
      await game.tap(2, 0);
      await game.tap(0, 1);
      await game.tap(1, 1);
      await game.action(1, 'undo');
      expect(game.cards, original);
      expect(game.toolbars[1]!.boardHints!.markers, isEmpty);
    },
  );

  test('Elevens accepts pairs and resumes a partial face trio', () async {
    final game = await cardGame(
      'elevens',
      state: {
        'cards': [
          'heart-ace',
          'spade-10',
          'club-king',
          'heart-jack',
          'diamond-queen',
          false,
          false,
          false,
          false,
        ],
        'stock': [],
        'selected': [],
      },
    );
    addTearDown(game.dispose);
    final start = game.cards;
    await game.move(0, 0, 2, 0);
    expect(game.cards, start);
    await game.move(1, 0, 0, 0);
    await game.tap(1, 1);
    await game.tap(2, 0);
    expect(game.cards['selected'], [5, 3]);
    final resumed = await cardGame('elevens', saved: game.stored);
    addTearDown(resumed.dispose);
    await resumed.tap(0, 1);
    expect(resumed.cards['cards'], List.filled(9, false));
    expect(resumed.note, contains('cleared the entire deck'));
  });

  test('Aces Up discards the lower rank and uncovers the last ace', () async {
    final game = await cardGame(
      'aces_up',
      state: {
        'piles': [
          ['heart-ace', 'spade-king'],
          ['spade-ace'],
          ['club-ace', 'diamond-ace'],
          [],
        ],
        'stock': [],
      },
    );
    addTearDown(game.dispose);
    final start = game.cards;
    await game.tap(1, 0);
    await game.move(2, 1, 0, 1);
    expect(game.cards, start);
    await game.tap(0, 1);
    expect(game.note, isNot(contains('You win')));
    await game.move(2, 1, 3, 0);
    expect(game.note, contains('You win'));
    expect(game.cards['piles'], [
      ['heart-ace'],
      ['spade-ace'],
      ['club-ace'],
      ['diamond-ace'],
    ]);
  });

  test('Aces Up displays long piles and deals below them', () async {
    final pile = [
      'diamond-ace',
      'heart-ace',
      for (var rank = 2; rank <= 10; rank++) 'heart-$rank',
      'heart-jack',
      'heart-queen',
      'heart-king',
    ];
    final game = await cardGame(
      'aces_up',
      state: {
        'piles': [
          pile,
          ['club-ace'],
          ['spade-ace'],
          [],
        ],
        'stock': ['club-5', 'club-4', 'club-3', 'club-2'],
      },
    );
    addTearDown(game.dispose);
    final stacks = game.toolbars[1]!.boardHints!.stacks!;
    expect(stacks.firstRow, 0);
    expect([
      for (var y = 0; y < pile.length; y++)
        game.state.table
            .getCell(VectorDefinition(0, y))
            .objects
            .single
            .variation,
    ], pile);
    await game.tap(1, stacks.lastRow! + 1);
    expect(game.cards['piles'][0], [...pile, 'club-2']);
    expect(game.cards['stock'], isEmpty);
  });
}
