import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

Map<String, dynamic> _deal({
  required List<String> hand,
  List<String> discard = const ['club-3'],
  List<String> draws = const [],
  List<String> red = const [],
  List<String> kings = const [],
  String phase = 'draw',
}) {
  final pack = [
    for (var copy = 0; copy < 2; copy++) ...[
      for (final suit in ['heart', 'diamond', 'club', 'spade'])
        for (final rank in [
          'ace',
          for (var n = 2; n <= 10; n++) '$n',
          'jack',
          'queen',
          'king',
        ])
          '$suit-$rank',
      'joker-black',
      'joker-red',
    ],
  ];
  const bot = ['club-5', 'diamond-5'];
  for (final card in [
    ...hand,
    ...discard,
    ...draws,
    ...red,
    ...kings,
    ...bot,
  ]) {
    expect(pack.remove(card), isTrue);
  }
  return {
    'phase': phase,
    'stock': [...pack, ...draws.reversed],
    'discard': discard,
    'you': {
      'hand': hand,
      'red': red,
      'melds': [for (var i = 0; i < 12; i++) [], kings],
    },
    'bot': {
      'hand': bot,
      'red': [],
      'melds': [for (var i = 0; i < 13; i++) []],
    },
  };
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('Canasta releases a rank on a second tap or its last meld', () async {
    final game = await cardGame(
      'canasta',
      state: _deal(
        phase: 'play',
        hand: ['heart-4', 'heart-5', 'spade-king'],
        kings: [
          'heart-king',
          'heart-king',
          'diamond-king',
          'diamond-king',
          'club-king',
          'club-king',
        ],
      ),
    );
    addTearDown(game.dispose);
    String? marker(int x, int y) =>
        game.toolbars[1]!.boardHints!.markerAt(VectorDefinition(x, y));
    final before = game.cards;
    await game.tap(2, 3);
    expect(marker(2, 3), 'selection');
    expect(marker(0, 1), 'selection');
    await game.tap(0, 1);
    expect(marker(2, 3), isNull);
    expect(marker(0, 1), isNull);
    await game.action(1, 'discard');
    expect(game.cards, before);

    await game.tap(0, 1);
    await game.action(1, 'meld');
    expect(game.cards['selected'], isNull);
    expect(game.cards['you']['hand'], ['heart-4', 'heart-5']);
    expect(marker(0, 1), 'move');
    expect(game.note, isNot(contains('Selected K')));
  });

  test(
    'Canasta keeps selections private and hands off only on discard',
    () async {
      final game = await cardGame(
        'canasta',
        confirmSeats: true,
        ids: [1, 2],
        saved: {
          'cards': {
            'version': 1,
            'game': 'Canasta',
            'variant': 'double',
            'humans': 2,
            'scores': {},
            'state': _deal(
              hand: ['heart-7', 'heart-7', 'heart-6', 'diamond-8'],
              discard: ['club-7'],
              draws: ['joker-red', 'club-8'],
            ),
          },
        },
      );
      addTearDown(game.dispose);
      const first = VectorDefinition(0, 3);
      expect(
        game.tableFor(1).getCell(first).objects.single.variation,
        'heart-6',
      );
      expect(
        game.tableFor(2).getCell(first).objects.single.variation,
        'club-5',
      );
      await game.action(1, 'take');
      await game.tap(0, 3);
      expect(game.round['turn'], 1);
      expect(game.noteFor(1), contains('Selected 6'));
      expect(game.noteFor(2), isNot(contains('Selected')));
      await game.action(1, 'discard');
      expect(game.round['turn'], 2);
      final before = game.cards;
      await game.action(1, 'draw');
      expect(game.cards, before);
      await game.action(2, 'draw');
      expect(game.noteFor(2), contains('Joker×1'));
      expect(game.noteFor(1), isNot(contains('Joker×1')));
      await game.tap(0, 3, player: 2);
      final restored = await cardGame(
        'canasta',
        confirmSeats: true,
        ids: [1, 2],
        saved: game.stored,
      );
      addTearDown(restored.dispose);
      expect(restored.round['turn'], 2);
      expect(restored.noteFor(2), contains('Selected 5'));
      await restored.action(2, 'discard');
      expect(restored.round['turn'], 1);
      expect(restored.cards['discard'], ['heart-6', 'club-5']);
    },
  );

  test('Canasta deals 108 cards, replacing red threes in both hands', () async {
    final game = await cardGame('canasta');
    addTearDown(game.dispose);
    final cards = game.cards;
    final all = [...cards['stock'] as List, ...cards['discard'] as List];
    for (final side in ['you', 'bot']) {
      final hand = cards[side]['hand'] as List;
      expect(hand, hasLength(15));
      expect(hand, isNot(contains('heart-3')));
      expect(hand, isNot(contains('diamond-3')));
      all.addAll(hand);
      all.addAll(cards[side]['red'] as List);
    }
    expect(all, hasLength(108));
    expect(all.toSet(), hasLength(54));
    for (final card in all.toSet()) {
      expect(all.where((entry) => entry == card), hasLength(2));
    }
    for (final x in [0, 6]) {
      final back = game
          .tableFor(1)
          .getCell(VectorDefinition(x, 0))
          .objects
          .single;
      expect(back.hidden, isTrue);
      expect(back.variation, isNull);
    }
  });

  test('Canasta replaces a red three, caps wilds and plays the bot', () async {
    final game = await cardGame(
      'canasta',
      state: _deal(
        hand: [
          'heart-4',
          'diamond-4',
          'club-4',
          'spade-4',
          'club-2',
          'spade-2',
          'heart-5',
          'spade-5',
        ],
        draws: ['heart-3', 'joker-red', 'joker-black'],
      ),
    );
    addTearDown(game.dispose);
    final before = game.cards;
    await game.action(1, 'take');
    await game.move(1, 3, 3, 0);
    expect(game.cards, before);
    await game.tap(0, 0);
    expect(game.cards['you']['red'], ['heart-3']);
    expect(game.cards['you']['hand'], hasLength(10));
    await game.tap(1, 3);
    await game.action(1, 'meld');
    for (var i = 0; i < 3; i++) {
      await game.action(1, 'wild');
    }
    final mixed = game.cards;
    expect(mixed['you']['melds'][3], hasLength(6));
    await game.action(1, 'wild');
    expect(game.cards, mixed);
    final restored = await cardGame('canasta', saved: game.stored);
    addTearDown(restored.dispose);
    await restored.action(1, 'meld');
    expect(restored.cards['you']['melds'][3], hasLength(7));
    final stock = restored.cards['stock'] as List;
    await restored.move(0, 3, 3, 0);
    expect(restored.cards['phase'], 'draw');
    expect((restored.cards['stock'] as List).length, lessThan(stock.length));
    expect(restored.cards['discard'], hasLength(3));
  });

  test('A natural pair melds the top discard and takes the rest', () async {
    final game = await cardGame(
      'canasta',
      state: _deal(
        hand: ['heart-7', 'heart-7', 'diamond-8', 'club-9'],
        discard: ['spade-3', 'joker-black', 'club-7'],
      ),
    );
    addTearDown(game.dispose);
    await game.tap(3, 0);
    expect(game.cards['discard'], isEmpty);
    expect(game.cards['you']['melds'][6], ['heart-7', 'heart-7', 'club-7']);
    expect(game.cards['you']['hand'], [
      'diamond-8',
      'club-9',
      'spade-3',
      'joker-black',
    ]);
    final before = game.cards;
    await game.action(1, 'draw');
    expect(game.cards, before);
  });

  test(
    'Only the one-canasta variant permits this final meld and discard',
    () async {
      final game = await cardGame(
        'canasta',
        state: _deal(
          hand: ['spade-king', 'heart-4'],
          red: ['heart-3'],
          kings: [
            'heart-king',
            'heart-king',
            'diamond-king',
            'diamond-king',
            'club-king',
            'club-king',
          ],
          phase: 'play',
        ),
      );
      addTearDown(game.dispose);
      await game.tap(0, 1);
      final before = game.cards;
      await game.action(1, 'meld');
      expect(game.cards, before);

      final saved = game.stored;
      saved['cards']['variant'] = 'quick';
      final quick = await cardGame('canasta', saved: saved);
      addTearDown(quick.dispose);
      await quick.action(1, 'meld');
      await quick.tap(0, 3);
      await quick.action(1, 'discard');
      expect(quick.cards['phase'], 'done');
      expect(quick.note, contains('You win · You 770 · Computer -10'));
      expect(quick.toolbars[1]!.boardHints!.moves, isEmpty);
    },
  );
}
