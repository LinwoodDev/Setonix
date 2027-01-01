import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

const _royal = [
  'heart-10',
  'heart-jack',
  'heart-queen',
  'heart-king',
  'heart-ace',
];

Future<ScriptGame> _hand({
  List<String> board = const [
    'heart-2',
    'club-5',
    'diamond-9',
    'heart-jack',
    'spade-queen',
  ],
  List<String> player = const ['club-ace', 'diamond-king'],
  List<String> left = const ['spade-3', 'club-8'],
  List<String> right = const ['spade-4', 'diamond-7'],
  List<String> actions = const [],
  List<int> ids = const [1],
}) async {
  final game = await cardGame(
    'poker',
    confirmSeats: ids.length > 1,
    ids: ids,
    saved: {
      'cards': {
        'version': 1,
        'game': 'Poker',
        'humans': ids.length,
        'variant': player.length == 4 ? 'omaha' : 'holdem',
        'scores': {},
        'state': {
          'hands': [player, left, right],
          'community': board,
          'actions': actions,
        },
      },
    },
  );
  addTearDown(game.dispose);
  return game;
}

Iterable<String> _actions(ScriptGame game) =>
    game.toolbars[1]!.actions.map((a) => a.id);

Iterable<String> _visible(ScriptGame game, int player) => game
    .tableFor(player)
    .cells
    .values
    .map((cell) => cell.objects.single.variation)
    .nonNulls;

Future<void> _callThrough(ScriptGame game) async {
  for (var i = 0; i < 16; i++) {
    final options = _actions(game);
    if (!options.contains('call') && !options.contains('check')) return;
    await game.action(1, options.contains('call') ? 'call' : 'check');
  }
  fail('Betting should stop after four capped streets');
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'three players see their own cards and folded hands stay private',
    () async {
      final game = await cardGame('poker', ids: [1, 2, 3]);
      addTearDown(game.dispose);
      final hands = (game.cards['hands'] as List).cast<List>();
      for (var player = 1; player <= 3; player++) {
        expect(_visible(game, player), unorderedEquals(hands[player - 1]));
      }
      await game.action(3, 'fold');
      expect(game.cards['actions'], isEmpty);
      await game.action(1, 'raise');
      expect(game.round['turn'], 2);
      expect(game.toolbars[2]!.actions.map((a) => a.label), contains('Call 3'));
      await game.action(2, 'call');
      expect(game.round['turn'], 3);
      await game.action(3, 'fold');
      expect(game.noteFor(3), isNot(contains('Your hand')));
      for (var street = 0; street < 3; street++) {
        expect(game.round['turn'], 2);
        await game.action(2, 'check');
        expect(game.round['turn'], 1);
        await game.action(1, 'check');
      }
      for (final player in [1, 2]) {
        expect(
          _visible(game, player),
          unorderedEquals([
            ...hands[0],
            ...hands[1],
            ...game.cards['community'] as List,
          ]),
        );
      }
    },
  );

  test('a third computer seat never stalls a two-player deal', () async {
    final game = await cardGame('poker', ids: [1, 2]);
    addTearDown(game.dispose);
    for (var i = 0; i < 32; i++) {
      final turn = game.round['turn'] as int;
      expect(turn, anyOf(1, 2));
      final options = game.toolbars[turn]!.actions.map((action) => action.id);
      if (!options.contains('call') && !options.contains('check')) {
        expect(game.note, contains('River'));
        expect(game.note, contains('**You**'));
        expect(game.noteFor(2), contains('**You**'));
        return;
      }
      await game.action(turn, options.contains('call') ? 'call' : 'check');
    }
    fail('The final hand was never scored');
  });

  test('an uncontested Omaha pot never exposes the winner’s cards', () async {
    final game = await _hand(
      ids: [1, 2, 3],
      board: _royal,
      player: ['heart-8', 'heart-9', 'diamond-2', 'spade-3'],
      left: ['club-3', 'diamond-4', 'heart-2', 'club-7'],
      right: ['spade-4', 'diamond-7', 'club-6', 'diamond-3'],
    );
    await game.action(1, 'fold');
    await game.action(2, 'fold');
    expect(game.noteFor(2), contains('Seat 3 wins'));
    expect(game.noteFor(3), contains('You win'));
    for (final player in [1, 2, 3]) {
      expect(
        _visible(game, player),
        unorderedEquals(game.cards['hands'][player - 1]),
      );
    }
  });

  test(
    'a long three-seat save restores the last call at the betting cap',
    () async {
      const street = [
        'check',
        'check',
        'bet',
        'raise',
        'raise',
        'raise',
        'call',
        'call',
      ];
      final game = await _hand(
        ids: [1, 2, 3],
        actions: [
          'call',
          'call',
          'raise',
          'raise',
          'raise',
          'call',
          'call',
          ...street,
          ...street,
          ...street.take(7),
        ],
      );
      expect(game.round['turn'], 3);
      expect(game.noteFor(3), contains('River'));
      expect(
        game.toolbars[3]!.actions.map((a) => a.id),
        isNot(contains('raise')),
      );
      await game.action(3, 'call');
      expect(game.note, contains('Pot 144 chips'));
      expect(game.note, contains('You win'));
      expect(game.noteFor(3), contains('Seat 1 wins'));
    },
  );

  test(
    'Hold’em takes blinds, hides rivals, saves the turn and pays the pot',
    () async {
      final game = await _hand();
      expect(game.note, contains('Pre-flop** · Pot 3'));
      expect(_actions(game), containsAll(['call', 'raise', 'fold']));
      final backs = game.state.table.cells.values
          .map((cell) => cell.objects.single)
          .where((card) => card.hidden);
      expect(backs, hasLength(9));
      expect(backs.map((card) => card.variation), everyElement(isNull));
      await game.action(1, 'check');
      expect(game.cards['actions'], isEmpty);
      await game.action(1, 'call');
      expect(game.note, contains('Flop** · Pot 6'));
      expect(_actions(game), containsAll(['check', 'bet']));
      expect(_actions(game), isNot(contains('fold')));
      await game.action(1, 'bet');
      expect(game.note, contains('Turn** · Pot 12'));
      final resumed = await cardGame('poker', saved: game.stored);
      addTearDown(resumed.dispose);
      expect(resumed.note, game.note);
      await resumed.action(1, 'bet');
      expect(resumed.note, contains('River** · Pot 24'));
      await resumed.action(1, 'check');
      expect(resumed.note, contains('You win'));
      expect(resumed.note, contains('| You | check | 8 | 66 |'));
      expect(
        resumed.state.table.cells.values.every((c) => !c.objects.single.hidden),
        isTrue,
      );
      final finished = resumed.cards;
      await resumed.action(1, 'bet');
      expect(resumed.cards, finished);
    },
  );

  test(
    'an uncontested raise ends the hand without revealing hidden cards',
    () async {
      final game = await _hand();
      await game.action(1, 'raise');
      expect(game.note, contains('Everyone else folded'));
      expect(game.note, contains('| You | raise | 4 | 53 |'));
      expect(
        game.state.table.cells.values.where((c) => c.objects.single.hidden),
        hasLength(9),
      );
      await game.action(1, 'new_deal');
      expect(game.cards['actions'], isEmpty);
      expect(game.note, contains('Pre-flop** · Pot 3'));
    },
  );

  test('folding leaves the two rivals to settle their hand', () async {
    final game = await _hand();
    await game.action(1, 'fold');
    expect(game.note, contains('CPU 1 wins'));
    expect(game.note, contains('| You | fold | 0 | 50 |'));
    expect(game.note, contains('| CPU 1 | check | 2 | 52 |'));
    expect(_actions(game), isNot(contains('call')));
  });

  test(
    'the board may play in Hold’em, with a cap and a three-way split',
    () async {
      final game = await _hand(
        board: _royal,
        actions: ['call', 'check', 'check'],
      );
      expect(game.note, contains('River'));
      await game.action(1, 'raise');
      expect(_actions(game), isNot(contains('raise')));
      expect(_actions(game), contains('call'));
      await game.action(1, 'call');
      expect(game.note, contains('Split pot'));
      expect('Royal flush'.allMatches(game.note), hasLength(3));
      expect('| 18 | 50 |'.allMatches(game.note), hasLength(3));
    },
  );

  test(
    'the odd chip skips a folded small blind and goes left of the button',
    () async {
      final game = await _hand(
        board: _royal,
        right: ['club-queen', 'diamond-7'],
      );
      await game.action(1, 'raise');
      await _callThrough(game);
      expect(game.note, contains('Split pot · CPU 2 & You'));
      expect(game.note, contains('| CPU 1 | fold | 1 | 49 |'));
      expect(game.note, contains('| CPU 2 | bet | 8 | 51 |'));
      expect(game.note, contains('| You | call | 8 | 50 |'));
    },
  );

  test(
    'Omaha requires exactly two private cards even on a royal board',
    () async {
      final game = await _hand(
        board: _royal,
        player: ['heart-8', 'heart-9', 'diamond-2', 'spade-3'],
        left: ['club-3', 'diamond-4', 'heart-2', 'club-7'],
        right: ['spade-4', 'diamond-7', 'club-6', 'diamond-3'],
      );
      await _callThrough(game);
      expect(game.note, contains('You win'));
      expect(game.note, contains('Straight flush'));
      expect(game.note, isNot(contains('Royal flush')));
    },
  );

  test('the ace-low straight loses to a six-high straight', () async {
    final game = await _hand(
      board: ['heart-2', 'club-3', 'spade-4', 'diamond-5', 'heart-9'],
      left: ['club-6', 'spade-queen'],
      right: ['diamond-10', 'club-jack'],
    );
    await _callThrough(game);
    expect(game.note, contains('CPU 1 wins'));
    expect(game.note, contains('**You** · Straight'));
  });

  test('a shared four of a kind is broken by the highest kicker', () async {
    final game = await _hand(
      board: ['heart-4', 'diamond-4', 'club-4', 'spade-4', 'heart-2'],
      left: ['club-king', 'diamond-8'],
      right: ['diamond-queen', 'spade-7'],
    );
    await _callThrough(game);
    expect(game.note, contains('You win'));
    expect('Four of a kind'.allMatches(game.note), hasLength(3));
    expect(game.note, isNot(contains('Split pot')));
  });

  test(
    'changing variants redeals and impossible betting histories reset',
    () async {
      final game = await _hand(actions: ['check']);
      expect(game.cards['actions'], isEmpty);
      await game.action(1, 'rules');
      await game.event(
        DialogCloseRequest(
          game.state.dialogs.single.id,
          GameDialogValue(const {}, 'omaha'),
        ),
        1,
      );
      expect(game.round['variant'], 'omaha');
      expect(game.cards['hands'], everyElement(hasLength(4)));
      await game.action(1, 'new_deal');
      expect(game.round['variant'], 'omaha');
    },
  );
}
