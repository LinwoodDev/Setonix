import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

Iterable<String?> _hand(GameTable table, int row) => table.cells.entries
    .where((entry) => entry.key.y >= row)
    .expand((entry) => entry.value.objects)
    .map((card) => card.variation);

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('Euchre keeps bids private until called and skips the lone player’s partner', () async {
    const players = [1, 2, 3, 4];
    final game = await cardGame('euchre', ids: players);
    addTearDown(game.dispose);
    for (final player in players) {
      expect(
        _hand(game.tableFor(player), 3),
        unorderedEquals((game.cards['hands'] as List)[player - 1]),
      );
    }
    await game.action(1, 'pass');
    expect(game.round['turn'], 2);
    await game.action(2, 'alone');
    expect(game.noteFor(2), contains('Calling trump alone.'));
    expect(game.noteFor(1), isNot(contains('Calling trump alone.')));
    await game.action(2, 'order');
    expect(game.round['turn'], 4);
    expect(_hand(game.tableFor(4), 3), hasLength(6));
    expect(_hand(game.tableFor(1), 3), hasLength(5));
    final before = game.cards;
    await game.tap(0, 3, player: 2);
    expect(game.cards, before);
    await game.tap(5, 3, player: 4);
    for (final player in [1, 2, 3]) {
      expect(game.round['turn'], player);
      final move = game.toolbars[player]!.boardHints!.moves!.first;
      await game.tap(move[0], move[1], player: player);
    }
    expect(game.cards['trick'], hasLength(3));
    expect((game.cards['hands'] as List)[3], hasLength(5));
    expect(game.noteFor(4), contains('East sits out.'));
  });

  test(
    'Durak alternates attacks and covers, then allows extras on pickup',
    () async {
      const players = [1, 2];
      final game = await cardGame(
        'durak',
        confirmSeats: true,
        ids: players,
        saved: {
          'cards': {
            'version': 1,
            'game': 'Durak',
            'humans': 2,
            'scores': {},
            'variant': 'classic',
            'state': {
              'hand': ['heart-9', 'diamond-9', 'diamond-10', 'spade-ace'],
              'bot': ['heart-10', 'spade-10', 'heart-jack', 'club-king'],
              'stock': [],
              'attack': [],
              'cover': [],
              'attacking': true,
              'trump': 'spade',
            },
          },
        },
      );
      addTearDown(game.dispose);
      for (final player in players) {
        expect(
          _hand(game.tableFor(player), 2),
          unorderedEquals(game.cards[player == 1 ? 'hand' : 'bot']),
        );
      }
      await game.tap(0, 2);
      expect(game.round['turn'], 2);
      expect(game.cards['cover'], isEmpty);
      await game.action(1, 'done');
      expect(game.round['turn'], 2);
      await game.tap(0, 2, player: 2);
      expect(game.round['turn'], 1);
      expect(game.cards['cover'], ['heart-10']);
      await game.tap(0, 2);
      await game.action(2, 'take');
      expect(game.round['turn'], 1);
      expect(game.cards['taking'], isTrue);
      final resumed = await cardGame(
        'durak',
        ids: players,
        confirmSeats: true,
        saved: game.stored,
      );
      addTearDown(resumed.dispose);
      expect(resumed.cards, game.cards);
      await resumed.tap(0, 2);
      expect(resumed.cards['attack'], ['heart-9', 'diamond-9', 'diamond-10']);
      expect(resumed.round['turn'], 1);
      await resumed.action(1, 'done');
      expect(resumed.cards['bot'], hasLength(7));
      expect(resumed.cards['attack'], isEmpty);
      expect(resumed.round['turn'], 1);
      await resumed.tap(0, 2);
      await resumed.action(2, 'take');
      await resumed.action(1, 'done');
      expect(resumed.noteFor(1), contains('You win!'));
      expect(resumed.noteFor(2), contains('Your opponent wins.'));
    },
  );

  test(
    'Durak saves a transferred attack and refills the new attacker first',
    () async {
      const players = [1, 2];
      final game = await cardGame(
        'durak',
        confirmSeats: true,
        ids: players,
        saved: {
          'cards': {
            'version': 1,
            'game': 'Durak',
            'humans': 2,
            'scores': {},
            'variant': 'transfer',
            'state': {
              'hand': [
                'heart-6',
                'heart-7',
                'diamond-7',
                'club-7',
                'club-8',
                'club-9',
              ],
              'bot': [
                'diamond-6',
                'diamond-8',
                'diamond-9',
                'diamond-10',
                'diamond-jack',
                'diamond-queen',
              ],
              'stock': ['spade-ace', 'spade-king'],
              'attack': [],
              'cover': [],
              'attacking': true,
              'trump': 'spade',
            },
          },
        },
      );
      addTearDown(game.dispose);
      await game.tap(0, 2);
      await game.action(2, 'transfer_1');
      expect(game.cards['attack'], ['heart-6', 'diamond-6']);
      expect(game.cards['attacking'], isFalse);
      final resumed = await cardGame(
        'durak',
        ids: players,
        confirmSeats: true,
        saved: game.stored,
      );
      addTearDown(resumed.dispose);
      expect(resumed.cards, game.cards);
      await resumed.tap(0, 2);
      expect(resumed.round['turn'], 1);
      await resumed.tap(0, 2);
      expect(resumed.round['turn'], 2);
      await resumed.action(2, 'done');
      expect(resumed.cards['bot'], contains('spade-king'));
      expect(resumed.cards['hand'], contains('spade-ace'));
      expect(resumed.round['turn'], 1);
    },
  );

  test(
    'Sevens gives each player a private hand and starts at the diamond seven',
    () async {
      const players = [1, 2, 3, 4];
      final game = await cardGame('sevens', ids: players);
      addTearDown(game.dispose);
      final hands = (game.cards['hands'] as List).cast<List>();
      for (final player in players) {
        expect(
          _hand(game.tableFor(player), 3),
          unorderedEquals(hands[player - 1]),
        );
      }
      final opener = hands.indexWhere((hand) => hand.contains('diamond-7')) + 1;
      final next = opener % 4 + 1;
      expect(game.round['turn'], opener);
      final first = game.toolbars[opener]!.boardHints!.moves!.single;
      final before = game.cards;
      await game.tap(first[0], first[1], player: next);
      expect(game.cards, before);
      await game.tap(first[0], first[1], player: opener);
      expect((game.cards['runs'] as List).first, ['diamond-7']);
      expect(game.round['turn'], next);
      final resumed = await cardGame(
        'sevens',
        confirmSeats: true,
        ids: players,
        saved: game.stored,
      );
      addTearDown(resumed.dispose);
      expect(resumed.round['turn'], next);
      expect(resumed.cards, game.cards);
    },
  );

  test('Sevens passes through two bot seats after two human turns', () async {
    List<String> suit(String name) => [
      '$name-ace',
      for (var i = 2; i <= 10; i++) '$name-$i',
      '$name-jack',
      '$name-queen',
      '$name-king',
    ];
    final game = await cardGame(
      'sevens',
      confirmSeats: true,
      ids: [1, 2],
      saved: {
        'cards': {
          'version': 1,
          'game': 'Sevens',
          'humans': 2,
          'scores': {},
          'state': {
            'hands': [
              suit('diamond'),
              suit('club'),
              suit('heart'),
              suit('spade'),
            ],
            'runs': [[], [], [], []],
          },
        },
      },
    );
    addTearDown(game.dispose);
    await game.tap(6, 3);
    expect(game.round['turn'], 2);
    expect((game.cards['runs'] as List)[1], isEmpty);
    await game.tap(6, 3, player: 2);
    expect(game.round['turn'], 1);
    expect(game.cards['runs'], [
      ['diamond-7'],
      ['club-7'],
      ['heart-7'],
      ['spade-7'],
    ]);
  });
}
