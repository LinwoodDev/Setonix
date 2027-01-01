import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

Map<String, dynamic> _schwimmen({
  List<String> center = const ['diamond-8', 'heart-10', 'diamond-7'],
  List<List<String>> opponents = const [
    ['club-9', 'diamond-9', 'spade-9'],
    ['club-queen', 'diamond-queen', 'spade-queen'],
    ['heart-8', 'spade-8', 'club-8'],
  ],
}) {
  final hands = [
    ['heart-ace', 'heart-king', 'club-7'],
    ...opponents,
  ];
  final used = {...center, ...hands.expand((cards) => cards)};
  final stock = [
    for (final suit in ['heart', 'diamond', 'club', 'spade'])
      for (final rank in ['7', '8', '9', '10', 'jack', 'queen', 'king', 'ace'])
        if (!used.contains('$suit-$rank')) '$suit-$rank',
  ];
  return {
    'hands': hands,
    'center': center,
    'stock': stock,
    'turns': 0,
    'passes': 0,
    'done': false,
  };
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('Schwimmen rotates private hands through a multiplayer knock', () async {
    final game = await cardGame(
      'schwimmen',
      confirmSeats: true,
      ids: [1, 2, 3],
      saved: {
        'cards': {
          'version': 1,
          'game': 'Schwimmen',
          'humans': 3,
          'variant': 'classic',
          'scores': {},
          'state': _schwimmen(),
        },
      },
    );
    addTearDown(game.dispose);
    const first = VectorDefinition(1, 4);
    expect(
      game.tableFor(1).getCell(first).objects.single.variation,
      'heart-ace',
    );
    expect(game.tableFor(2).getCell(first).objects.single.variation, 'club-9');
    expect(
      game.tableFor(3).getCell(first).objects.single.variation,
      'club-queen',
    );
    expect(game.noteFor(1), contains('Your score · 21'));
    expect(game.noteFor(2), contains('Your score · 30.5'));
    await game.action(1, 'knock');
    expect(game.round['turn'], 2);
    final before = game.cards;
    await game.action(1, 'pass');
    await game.action(3, 'pass');
    expect(game.cards, before);
    final restored = await cardGame(
      'schwimmen',
      confirmSeats: true,
      ids: [1, 2, 3],
      saved: game.stored,
    );
    addTearDown(restored.dispose);
    await restored.move(1, 4, 2, 2, player: 2);
    expect(restored.cards['center'][1], 'club-9');
    expect(restored.round['turn'], 3);
    expect(restored.cards['done'], isFalse);
    await restored.action(3, 'pass');
    expect(restored.cards['done'], isTrue);
    expect(restored.noteFor(1), contains('West · 10'));
    expect(restored.noteFor(2), contains('You · 10'));
  });

  test(
    'Old Maid keeps the draw private and passes play to the next hand',
    () async {
      final game = await cardGame(
        'old_maid',
        confirmSeats: true,
        ids: [1, 2, 3, 4],
        saved: {
          'cards': {
            'version': 1,
            'game': 'Old Maid',
            'humans': 4,
            'variant': 'peter',
            'scores': {},
            'state': {
              'hands': [
                ['heart-9', 'spade-jack'],
                ['diamond-9', 'club-ace'],
                ['spade-ace'],
                [],
              ],
            },
          },
        },
      );
      addTearDown(game.dispose);
      const first = VectorDefinition(0, 2);
      expect(
        game.tableFor(1).getCell(first).objects.single.variation,
        'heart-9',
      );
      expect(
        game.tableFor(2).getCell(first).objects.single.variation,
        'diamond-9',
      );
      await game.tap(0, 0);
      expect(game.round['turn'], 2);
      expect(game.noteFor(1), contains('You drew 9♦'));
      expect(game.noteFor(3), isNot(contains('9♦')));
      final before = game.cards;
      await game.tap(0, 0, player: 4);
      expect(game.cards, before);
      await game.tap(0, 0, player: 2);
      expect(game.noteFor(1), contains('You lose with J♠'));
      expect(game.noteFor(2), contains('You are safe!'));
      expect(game.noteFor(3), isNot(contains('You drew')));
    },
  );

  test('Schwimmen resumes the last turn and stops at 31', () async {
    final game = await cardGame('schwimmen', state: _schwimmen());
    addTearDown(game.dispose);
    final back = game.tableFor(1).getCell(const VectorDefinition(1, 0));
    expect(back.objects.single.hidden, isTrue);
    expect(back.objects.single.variation, isNull);
    final before = game.cards;
    await game.move(3, 4, 2, 0);
    expect(game.cards, before);
    await game.action(1, 'pass');
    expect(game.cards['knock'], 2);
    expect(game.note, contains('West knocked'));
    final saved = await cardGame('schwimmen', saved: game.stored);
    addTearDown(saved.dispose);
    await saved.action(1, 'knock');
    expect(saved.cards, game.cards);
    await saved.tap(3, 4);
    await saved.tap(2, 2);
    expect(saved.cards['done'], isTrue);
    expect(saved.note, contains('You · 31'));
    expect(saved.note, contains('West · 30.5'));
    expect(saved.toolbars[1]!.boardHints!.moves, isEmpty);
    expect(
      saved
          .tableFor(1)
          .cells
          .values
          .every((cell) => !cell.objects.single.hidden),
      isTrue,
    );
  });

  test('Four passes replace the entire center and a knock ends play', () async {
    final game = await cardGame(
      'schwimmen',
      state: _schwimmen(
        center: ['heart-7', 'diamond-10', 'diamond-9'],
        opponents: [
          ['club-9', 'club-10', 'spade-ace'],
          ['club-queen', 'club-jack', 'spade-7'],
          ['club-8', 'club-ace', 'spade-8'],
        ],
      ),
    );
    addTearDown(game.dispose);
    final stock = game.cards['stock'] as List;
    await game.action(1, 'pass');
    expect(game.cards['stock'], hasLength(14));
    expect(game.cards['center'], stock.reversed.take(3).toList());
    expect(game.cards['passes'], 0);
    await game.action(1, 'knock');
    expect(game.cards['knock'], 1);
    expect(game.cards['done'], isTrue);
  });

  test('Feuer ends the deal immediately after swapping all cards', () async {
    final game = await cardGame(
      'schwimmen',
      saved: {
        'cards': {
          'version': 1,
          'game': 'Schwimmen',
          'humans': 1,
          'variant': 'fire',
          'scores': {},
          'state': _schwimmen(center: ['spade-ace', 'diamond-ace', 'club-ace']),
        },
      },
    );
    addTearDown(game.dispose);
    await game.action(1, 'swap');
    expect(game.cards['center'], ['heart-ace', 'heart-king', 'club-7']);
    expect(game.note, contains('Feuer!'));
    expect(game.note, contains('You · 32'));
    expect(game.note, contains('Lost this deal · West, North, East'));
  });

  test('Schwarzer Peter skips empty hands and conceals the odd jack', () async {
    final game = await cardGame(
      'old_maid',
      state: {
        'hands': [
          ['heart-9'],
          [],
          ['diamond-9', 'spade-jack'],
          [],
        ],
      },
    );
    addTearDown(game.dispose);
    expect(game.round['variant'], 'peter');
    expect(game.note, contains("North's face-down cards"));
    expect(
      game
          .tableFor(1)
          .getCell(const VectorDefinition(1, 0))
          .objects
          .single
          .variation,
      isNull,
    );
    final before = game.cards;
    await game.tap(0, 2);
    await game.action(1, 'watch');
    expect(game.cards, before);
    await game.tap(0, 0);
    expect(game.cards['paired'], isTrue);
    expect(game.note, contains('North loses with J♠'));
    expect(
      game.tableFor(1).getCell(VectorDefinition.zero).objects.single.variation,
      'spade-jack',
    );
    final saved = await cardGame('old_maid', saved: game.stored);
    addTearDown(saved.dispose);
    expect(saved.note, game.note);
    await saved.tap(0, 0);
    expect(saved.cards, game.cards);
  });

  test('Old Maid pairs opposite colours and leaves one queen', () async {
    final game = await cardGame(
      'old_maid',
      saved: {
        'cards': {
          'version': 1,
          'game': 'Old Maid',
          'humans': 1,
          'variant': 'queen',
          'scores': {},
          'state': {
            'hands': [
              ['spade-queen', 'heart-3'],
              ['club-3'],
              [],
              [],
            ],
          },
        },
      },
    );
    addTearDown(game.dispose);
    await game.tap(0, 0);
    expect(game.cards['paired'], isTrue);
    expect(game.note, contains('You lose with Q♠'));
    await game.action(1, 'new_deal');
    expect(game.round['variant'], 'queen');
  });
}
