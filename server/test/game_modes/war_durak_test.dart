import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

final _deck = [
  for (final suit in ['heart', 'diamond', 'club', 'spade'])
    for (final rank in [
      'ace',
      for (int i = 2; i <= 10; i++) '$i',
      'jack',
      'queen',
      'king',
    ])
      '$suit-$rank',
];

Map<String, dynamic> _war() {
  const left = ['heart-6', 'heart-2', 'heart-3', 'heart-king', 'heart-ace'];
  const right = [
    'diamond-6',
    'diamond-3',
    'diamond-2',
    'diamond-queen',
    'diamond-king',
  ];
  final rest = _deck.where((c) => !left.contains(c) && !right.contains(c));
  return {
    'hand': [...left, ...rest.take(21)],
    'bot': [...right, ...rest.skip(21)],
    'pot': [],
    'battles': 0,
    'prize': 0,
  };
}

Map<String, dynamic> _durak({
  required List<String> hand,
  required List<String> bot,
  String? attack,
}) => {
  'hand': hand,
  'bot': bot,
  'stock': [],
  'attack': [?attack],
  'cover': [],
  'attacking': attack == null,
  'trump': 'spade',
};

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  for (final (variant, prize) in [('classic', 10), ('short', 6)]) {
    test('War $variant saves ties and awards the whole pot', () async {
      final game = await cardGame(
        'war',
        saved: {
          'cards': {
            'version': 1,
            'game': 'War',
            'humans': 1,
            'scores': {},
            'variant': variant,
            'state': _war(),
          },
        },
      );
      addTearDown(game.dispose);
      final back = game.state.table
          .getCell(VectorDefinition.zero)
          .objects
          .single;
      expect(back.hidden, isTrue);
      expect(back.variation, isNull);
      await game.move(0, 0, 1, 0);
      expect(game.cards['pot'], ['heart-6', 'diamond-6']);
      final resumed = await cardGame('war', saved: game.stored);
      addTearDown(resumed.dispose);
      expect(resumed.cards, game.cards);
      await resumed.tap(0, 0);
      expect(resumed.cards['prize'], prize);
      expect(resumed.cards['pot'], isEmpty);
      expect(resumed.cards['hand'], hasLength(26 + prize ~/ 2));
      expect([
        ...(resumed.cards['hand'] as List),
        ...(resumed.cards['bot'] as List),
      ], unorderedEquals(_deck));
    });
  }

  test(
    'War reserves a last card for each side and handles a final tie',
    () async {
      const last = ['club-ace', 'spade-ace', 'heart-6', 'diamond-6'];
      final game = await cardGame(
        'war',
        state: {
          'hand': ['club-ace'],
          'bot': ['spade-ace'],
          'pot': [
            ..._deck.where((card) => !last.contains(card)),
            ...last.skip(2),
          ],
          'left': 'heart-6',
          'right': 'diamond-6',
          'battles': 7,
          'prize': 0,
        },
      );
      addTearDown(game.dispose);
      await game.action(1, 'fast');
      expect(game.cards['pot'], hasLength(52));
      expect(game.note, contains('Draw.'));
      final before = game.cards;
      await game.action(1, 'flip');
      expect(game.cards, before);
    },
  );

  test('Durak throws in a covering rank and waits for pickup before declaring victory', () async {
    final game = await cardGame(
      'durak',
      state: _durak(
        hand: ['heart-9', 'club-10'],
        bot: ['heart-10', 'diamond-queen'],
      ),
    );
    addTearDown(game.dispose);
    await game.tap(0, 2);
    expect(game.cards['cover'], ['heart-10']);
    await game.move(0, 2, 1, 0);
    expect(game.cards['attack'], ['heart-9', 'club-10']);
    expect(game.note, contains('Computer takes'));
    await game.action(1, 'done');
    expect(game.cards['bot'], hasLength(4));
    expect(game.note, contains('You win!'));
  });

  test(
    'Durak requires a legal cover and gives a successful defender the lead',
    () async {
      final game = await cardGame(
        'durak',
        state: _durak(
          hand: ['heart-king', 'spade-6'],
          bot: ['diamond-10'],
          attack: 'heart-ace',
        ),
      );
      addTearDown(game.dispose);
      final before = game.cards;
      await game.tap(0, 2);
      await game.action(1, 'done');
      expect(game.cards, before);
      await game.move(1, 2, 0, 1);
      expect(game.cards['cover'], ['spade-6']);
      final resumed = await cardGame('durak', saved: game.stored);
      addTearDown(resumed.dispose);
      await resumed.action(1, 'done');
      expect(resumed.cards['attacking'], isTrue);
      expect(resumed.cards['attack'], isEmpty);
      expect(resumed.cards['hand'], ['heart-king']);
    },
  );

  test('Durak transfer requires the variant and a matching rank', () async {
    final state = _durak(
      hand: ['diamond-7', 'heart-queen'],
      bot: ['club-8', 'diamond-8', 'club-king'],
      attack: 'heart-7',
    );
    final classic = await cardGame('durak', state: state);
    addTearDown(classic.dispose);
    await classic.action(1, 'transfer_1');
    expect(classic.cards, state);
    final saved = classic.stored;
    (saved['cards'] as Map)['variant'] = 'transfer';
    final game = await cardGame('durak', saved: saved);
    addTearDown(game.dispose);
    await game.action(1, 'transfer_2');
    expect(game.cards, state);
    await game.action(1, 'transfer_1');
    expect(game.cards['attack'], ['heart-7', 'diamond-7']);
    expect(game.cards['attacking'], isTrue);
    expect(game.note, contains('Computer takes'));
  });

  test(
    'Durak deals 36 cards, refills and reaches a result with legal plays',
    () async {
      final game = await cardGame('durak');
      addTearDown(game.dispose);
      expect(game.cards['stock'], hasLength(24));
      final trump = (game.cards['stock'] as List).first;
      for (var turn = 0; turn < 150; turn++) {
        final state = game.cards;
        final remaining = [
          for (final pile in ['stock', 'hand', 'bot', 'attack', 'cover'])
            ...(state[pile] as List),
        ];
        expect(remaining.toSet(), hasLength(remaining.length));
        expect(remaining.length.isEven, isTrue);
        if ((state['stock'] as List).isNotEmpty) {
          expect((state['stock'] as List).first, trump);
        }
        final toolbar = game.toolbars[1]!;
        final moves = toolbar.boardHints!.moves!;
        final actions = toolbar.actions.map((a) => a.id);
        if (moves.isNotEmpty) {
          await game.tap(moves.first[0], moves.first[1]);
        } else if (actions.contains('done')) {
          await game.action(1, 'done');
        } else if (actions.contains('take')) {
          await game.action(1, 'take');
        } else {
          expect(state['stock'], isEmpty);
          expect(state['attack'], isEmpty);
          expect([state['bot'], state['hand']], contains(isEmpty));
          return;
        }
      }
      fail('The seeded deal did not finish.');
    },
  );
}
