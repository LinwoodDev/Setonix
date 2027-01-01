import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

List<List<String>> _foundations(
  int hearts,
  int diamonds,
  int clubs,
  int spades,
) {
  const suits = ['heart', 'diamond', 'club', 'spade'];
  const ranks = [
    'ace',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '10',
    'jack',
    'queen',
    'king',
  ];
  return [
    for (final (i, count) in [hearts, diamonds, clubs, spades].indexed)
      [for (final rank in ranks.take(count)) '${suits[i]}-$rank'],
  ];
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Spider deals one row at a time and undo restores anonymous backs',
    () async {
      final game = await cardGame('spider');
      addTearDown(game.dispose);
      final start = game.cards;
      expect(start['stock'], hasLength(50));
      expect(start['hidden'], [5, 5, 5, 5, 4, 4, 4, 4, 4, 4]);
      final backs = game.state.table.cells.values
          .map((cell) => cell.objects.single)
          .where((card) => card.hidden);
      expect(backs, hasLength(45));
      expect(backs.every((card) => card.variation == null), isTrue);
      await game.tap(0, 0);
      expect(game.cards['stock'], hasLength(40));
      for (final (i, pile) in (game.cards['columns'] as List).indexed) {
        expect(pile, hasLength(i < 4 ? 7 : 6));
      }
      await game.action(1, 'undo');
      expect(game.cards, start);
    },
  );

  test(
    'Spider moves suited runs, flips a back and clears the final king to ace',
    () async {
      final game = await cardGame(
        'spider',
        state: {
          'columns': [
            ['spade-king', 'spade-3', 'spade-2', 'spade-ace'],
            [
              'spade-queen',
              'spade-jack',
              'spade-10',
              'spade-9',
              'spade-8',
              'spade-7',
              'spade-6',
              'spade-5',
              'spade-4',
            ],
            for (var i = 0; i < 8; i++) [],
          ],
          'hidden': [1, for (var i = 0; i < 9; i++) 0],
          'stock': [],
          'complete': List.filled(7, 'spade'),
        },
      );
      addTearDown(game.dispose);
      await game.move(0, 2, 1, 9);
      expect(game.cards['hidden'][0], 0);
      expect(game.cards['columns'][1], hasLength(12));
      expect([
        for (var y = 1; y <= 12; y++)
          game.state.table
              .getCell(VectorDefinition(1, y))
              .objects
              .single
              .variation,
      ], game.cards['columns'][1]);
      await game.tap(1, 1);
      // Keeping the existing rules should preserve the selected run as well.
      await game.action(1, 'rules');
      await game.event(
        DialogCloseRequest(
          game.state.dialogs.single.id,
          GameDialogValue(const {}, 'one'),
        ),
        1,
      );
      await game.tap(0, 1);
      expect(game.cards['complete'], hasLength(8));
      expect(game.note, contains('You win'));
      await game.action(1, 'undo');
      expect(game.cards['complete'], hasLength(7));
    },
  );

  test(
    'Klondike hides the deal and recycles the waste in draw order',
    () async {
      final game = await cardGame('klondike');
      addTearDown(game.dispose);
      expect(game.round['variant'], 'one');
      expect(game.cards['stock'], hasLength(24));
      for (var x = 0; x < 7; x++) {
        for (var y = 1; y <= x; y++) {
          final cell = game.state.table.getCell(VectorDefinition(x, y));
          expect(cell.objects.single.hidden, isTrue);
          expect(cell.objects.single.variation, isNull);
        }
      }
      await game.tap(0, 0);
      expect(game.cards['waste'], hasLength(1));
      await game.action(1, 'rules');
      await game.event(
        DialogCloseRequest(
          game.state.dialogs.single.id,
          GameDialogValue(const {}, 'three'),
        ),
        1,
      );
      expect(game.round['variant'], 'three');
      final stock = game.cards['stock'] as List;
      expect(stock, hasLength(24));
      for (var pass = 1; pass <= 8; pass++) {
        await game.action(1, 'draw');
        expect(game.cards['waste'], stock.reversed.take(pass * 3));
        final fan = game.state.table.getCell(const VectorDefinition(1, 0));
        expect(
          fan.objects.map((card) => card.variation),
          (game.cards['waste'] as List).reversed.take(3),
        );
      }
      await game.action(1, 'recycle');
      expect(game.cards['stock'], stock);
      expect(game.cards['waste'], isEmpty);
      final resumed = await cardGame('klondike', saved: game.stored);
      addTearDown(resumed.dispose);
      await resumed.move(0, 0, 1, 0);
      expect(resumed.cards['waste'], stock.reversed.take(3));
    },
  );

  test('Klondike exposes only the top of a shrinking three-card fan', () async {
    final game = await cardGame(
      'klondike',
      saved: {
        'cards': {
          'version': 1,
          'game': 'Klondike',
          'variant': 'three',
          'scores': {},
          'state': {
            'foundations': _foundations(10, 13, 13, 13),
            'stock': [],
            'waste': ['heart-king', 'heart-queen', 'heart-jack'],
            'columns': List.generate(7, (_) => []),
            'hidden': List.filled(7, 0),
          },
        },
      },
    );
    addTearDown(game.dispose);
    const waste = VectorDefinition(1, 0);
    const home = VectorDefinition(3, 0);
    final start = game.cards;
    await game.event(ObjectsMoved('', [1], waste, home), 1);
    expect(game.cards, start);
    for (final rank in ['jack', 'queen', 'king']) {
      final cards = game.state.table.getCell(waste).objects;
      expect(cards.first.variation, 'heart-$rank');
      expect(
        cards.map((card) => card.variation),
        (game.cards['waste'] as List).reversed,
      );
      await game.move(1, 0, 3, 0);
    }
    expect(game.state.table.getCell(waste).objects, isEmpty);
    expect(game.note, contains('You win'));
  });

  test(
    'Klondike keeps six backs and a full descending run on the board',
    () async {
      final suits = _foundations(13, 13, 13, 13);
      final hidden = suits[1].take(6);
      final run = [for (var i = 12; i >= 0; i--) suits[i.isEven ? 0 : 2][i]];
      final column = [...hidden, ...run];
      final game = await cardGame(
        'klondike',
        state: {
          'foundations': _foundations(0, 0, 0, 13),
          'stock': [
            for (final suit in suits.take(3))
              for (final card in suit)
                if (!column.contains(card)) card,
          ],
          'waste': [],
          'columns': [for (var i = 0; i < 6; i++) [], column],
          'hidden': [0, 0, 0, 0, 0, 0, 6],
        },
      );
      addTearDown(game.dispose);
      expect(game.toolbars[1]!.boardHints!.stacks?.lastRow, 19);
      expect(
        [
          for (var y = 1; y <= column.length; y++)
            game.state.table
                .getCell(VectorDefinition(6, y))
                .objects
                .single
                .variation,
        ],
        [...List.filled(6, null), ...run],
      );
      await game.move(6, 7, 0, 1);
      expect(game.cards['columns'][0], run);
      expect(game.cards['hidden'][6], 5);
      expect(
        game.state.table.getCell(const VectorDefinition(6, 19)).objects,
        isEmpty,
      );
    },
  );

  test(
    'Klondike moves whole runs and turns up the newly exposed card',
    () async {
      final game = await cardGame(
        'klondike',
        state: {
          'foundations': _foundations(10, 10, 10, 10),
          'stock': [
            'diamond-jack',
            'diamond-queen',
            'club-jack',
            'club-queen',
            'spade-queen',
            'heart-jack',
          ],
          'waste': ['heart-king'],
          'columns': [
            ['club-king'],
            ['spade-king', 'heart-queen', 'spade-jack'],
            ['diamond-king'],
            [],
            [],
            [],
            [],
          ],
          'hidden': [0, 1, 0, 0, 0, 0, 0],
        },
      );
      addTearDown(game.dispose);
      final start = game.cards;
      await game.move(1, 1, 3, 1); // Face down.
      await game.move(1, 2, 2, 1); // Red on red.
      await game.move(1, 2, 3, 1); // Only a king can fill the gap.
      expect(game.cards, start);
      await game.tap(1, 2);
      await game.tap(0, 1);
      expect(game.cards['columns'][0], [
        'club-king',
        'heart-queen',
        'spade-jack',
      ]);
      expect(game.cards['hidden'][1], 0);
      final exposed = game.state.table.getCell(const VectorDefinition(1, 1));
      expect(exposed.objects.single.variation, 'spade-king');
      await game.move(1, 0, 3, 1);
      expect(game.cards['waste'], isEmpty);
      await game.move(0, 3, 6, 0);
      expect(game.cards['foundations'][3].last, 'spade-jack');
      await game.move(6, 0, 0, 2);
      expect(game.cards['columns'][0].last, 'spade-jack');
    },
  );

  test(
    'Klondike completes the last suit from the waste and can undo',
    () async {
      final game = await cardGame(
        'klondike',
        state: {
          'foundations': _foundations(12, 13, 13, 13),
          'stock': [],
          'waste': ['heart-king'],
          'columns': List.generate(7, (_) => []),
          'hidden': List.filled(7, 0),
        },
      );
      addTearDown(game.dispose);
      await game.move(1, 0, 3, 0);
      final result = game.state.dialogs.single;
      expect(result.title, contains('You win!'));
      expect(result.metrics['Moves'], '1');
      expect(result.metrics['Points'], '625');
      expect(result.metrics['Time'], isNotNull);
      final saved = game.stored;
      (saved['cards'] as Map)['elapsedMs'] = 125000;
      final restored = await cardGame('klondike', saved: saved);
      addTearDown(restored.dispose);
      final summary = restored.state.dialogs.single;
      expect(summary.metrics['Time'], '02:05');
      await restored.event(
        DialogCloseRequest(summary.id, GameDialogValue(const {}, 'new_deal')),
        1,
      );
      expect(restored.state.dialogs, isEmpty);
      expect(restored.round['moves'], 0);
      expect(restored.round['elapsedMs'], 0);
      expect(result.actions!.last.id, 'new_deal');
      expect(game.note, contains('You win'));
      await game.action(1, 'undo');
      expect(game.state.dialogs, isEmpty);
      expect(game.cards['waste'], ['heart-king']);
      expect(game.note, isNot(contains('You win')));
    },
  );

  test(
    'FreeCell reserves the empty destination when calculating capacity',
    () async {
      final game = await cardGame(
        'freecell',
        state: {
          'foundations': _foundations(10, 10, 10, 10),
          'cells': [
            ['diamond-jack'],
            ['club-jack'],
            ['heart-jack'],
            ['spade-queen'],
          ],
          'columns': [
            ['heart-queen', 'spade-jack'],
            ['club-king'],
            ['heart-king'],
            ['spade-king'],
            ['diamond-king'],
            ['club-queen'],
            ['diamond-queen'],
            [],
          ],
        },
      );
      addTearDown(game.dispose);
      final start = game.cards;
      await game.move(0, 1, 7, 1);
      await game.move(0, 2, 0, 0);
      expect(game.cards, start);
      await game.move(0, 1, 1, 1);
      expect(game.cards['columns'][1], [
        'club-king',
        'heart-queen',
        'spade-jack',
      ]);
      await game.action(1, 'undo');
      await game.move(0, 0, 5, 0);
      await game.move(0, 1, 7, 1);
      expect(game.cards['columns'][7], ['heart-queen', 'spade-jack']);
      await game.move(7, 2, 0, 0);
      expect(game.cards['cells'][0], ['spade-jack']);
    },
  );

  test('FreeCell same-suit rules keep entire long columns playable', () async {
    final run = [
      'heart-king',
      'heart-queen',
      'heart-jack',
      'heart-10',
      'heart-9',
      'heart-8',
      'heart-7',
      'heart-6',
    ];
    final game = await cardGame(
      'freecell',
      saved: {
        'cards': {
          'version': 1,
          'game': 'FreeCell',
          'variant': 'suit',
          'scores': {},
          'state': {
            'foundations': _foundations(5, 13, 12, 13),
            'cells': [[], [], [], []],
            'columns': [
              run,
              ['club-king'],
              for (var i = 0; i < 6; i++) [],
            ],
          },
        },
      },
    );
    addTearDown(game.dispose);
    final start = game.cards;
    await game.move(0, 2, 1, 1); // Red queen onto black king.
    expect(game.cards, start);
    await game.move(0, 1, 2, 1);
    expect(game.cards['columns'][2], run);
    for (var i = run.length; i > 0; i--) {
      await game.move(2, i, 4, 0);
    }
    await game.move(1, 1, 6, 0);
    expect(game.note, contains('You win'));
  });
}
