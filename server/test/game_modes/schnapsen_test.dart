import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

Future<ScriptGame> _deal(
  List<String> hand,
  List<String> other,
  String turned, {
  List<String> actions = const [],
  int humans = 1,
}) async {
  final six = hand.length == 6;
  final cards = [
    for (final suit in ['club', 'spade', 'heart', 'diamond'])
      for (final rank in ['ace', '10', 'king', 'queen', 'jack', if (six) '9'])
        '$suit-$rank',
  ]..removeWhere((c) => hand.contains(c) || other.contains(c) || c == turned);
  final game = await cardGame(
    'schnapsen',
    confirmSeats: humans > 1,
    ids: [for (var i = 1; i <= humans; i++) i],
    saved: {
      'cards': {
        'version': 1,
        'game': 'Schnapsen',
        'variant': six ? 'sixty_six' : 'schnapsen',
        'humans': humans,
        'scores': {},
        'state': {
          'deck': [...hand, ...other, ...cards, turned],
          'actions': actions,
        },
      },
    },
  );
  addTearDown(game.dispose);
  return game;
}

List<String> _actions(ScriptGame game, [int player = 1]) =>
    game.toolbars[player]!.actions.map((action) => action.id).toList();

String? _face(ScriptGame game, int x, int y, [int player = 1]) => game
    .tableFor(player)
    .getCell(VectorDefinition(x, y))
    .objects
    .singleOrNull
    ?.variation;

List<String?> _choices(ScriptGame game) => [
  for (final move in game.toolbars[1]!.boardHints!.moves!)
    _face(game, move[0], move[1]),
];

Future<void> _playThroughStock(ScriptGame game, int tricks) async {
  for (var i = 0; i < tricks; i++) {
    if (i > 0) await game.action(1, 'next');
    final moves = game.toolbars[1]!.boardHints!.moves!;
    expect(moves, isNotEmpty, reason: 'Trick ${i + 1}');
    final positions = moves.map((move) => move.first).toList()..sort();
    await game.tap(positions.first, 3);
  }
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'the rules dialog changes the deck and keeps opposing cards private',
    () async {
      final game = await cardGame('schnapsen');
      addTearDown(game.dispose);
      final deck = (game.cards['deck'] as List).cast<String>();
      expect(deck.toSet(), hasLength(20));
      expect(deck, everyElement(matches(r'-(10|jack|queen|king|ace)$')));
      expect(_choices(game), hasLength(5));
      await game.action(1, 'rules');
      final dialog = game.sent.whereType<DialogOpened>().last.dialog;
      await game.event(
        DialogCloseRequest(dialog.id, GameDialogValue(const {}, 'sixty_six')),
        1,
      );
      expect((game.cards['deck'] as List).toSet(), hasLength(24));
      expect(_choices(game), hasLength(6));
      for (var x = 0; x < 6; x++) {
        final card = game
            .tableFor(1)
            .getCell(VectorDefinition(x, 0))
            .objects
            .single;
        expect(card.hidden, isTrue);
        expect(card.variation, isNull);
      }
      expect(_face(game, 5, 1), isNull);
      await game.action(1, 'new_deal');
      expect(game.round['variant'], 'sixty_six');
      expect(game.cards['deck'], hasLength(24));
    },
  );

  test(
    'exchange, close, then go out on a trump marriage before a reply',
    () async {
      final game = await _deal(
        ['heart-jack', 'heart-10', 'heart-king', 'heart-queen', 'club-jack'],
        ['spade-king', 'spade-ace', 'diamond-king', 'diamond-ace', 'club-ace'],
        'heart-ace',
      );
      await game.action(1, 'exchange');
      expect(_face(game, 4, 1), 'heart-jack');
      expect(_face(game, 0, 3), 'heart-ace');
      await game.action(1, 'close');
      expect(_face(game, 4, 1), isNull);
      await game.move(0, 3, 2, 2);
      expect(game.note, contains('You 15'));
      await game.action(1, 'next');
      await game.tap(0, 3);
      await game.action(1, 'next');
      expect(game.note, contains('You 29'));
      await game.tap(0, 3);
      expect(game.note, contains('You win! 3 game points.'));
      expect(game.note, contains('You 69'));
      expect(_face(game, 2, 1), isNull);
      expect(_choices(game), isEmpty);
    },
  );

  test(
    'first marriage waits for a trick and the follower must overtake',
    () async {
      final game = await _deal(
        [
          'spade-queen',
          'spade-king',
          'diamond-ace',
          'diamond-jack',
          'heart-king',
        ],
        ['spade-ace', 'club-queen', 'club-10', 'diamond-queen', 'diamond-king'],
        'heart-10',
      );
      await game.action(1, 'close');
      await game.tap(0, 3);
      expect(game.note, contains('You 0 (+20 pending)'));
      await game.action(1, 'next');
      expect(_choices(game), ['diamond-ace']);
      expect(game.note, contains('Computer declared 20'));
      final restored = await cardGame('schnapsen', saved: game.stored);
      addTearDown(restored.dispose);
      expect(restored.note, game.note);
      await restored.tap(2, 3);
      expect(restored.cards, game.cards);
      await restored.tap(1, 3);
      // The captured queen and ace release the 20-point marriage.
      expect(restored.note, contains('You 34'));
      expect(restored.note, isNot(contains('pending')));
    },
  );

  test('closing without reaching 66 loses even with more points', () async {
    final game = await _deal(
      ['heart-ace', 'heart-10', 'club-jack', 'spade-jack', 'diamond-jack'],
      ['club-ace', 'spade-ace', 'diamond-ace', 'club-10', 'spade-10'],
      'heart-king',
      actions: ['close'],
    );
    for (var i = 0; i < 5; i++) {
      if (i > 0) await game.action(1, 'next');
      await game.tap(0, 3);
    }
    expect(game.note, contains('You 41 · Computer 39'));
    expect(game.note, contains('Computer wins. 3 game points.'));
  });

  test('a void follower must trump once the stock is closed', () async {
    final game = await _deal(
      ['spade-jack', 'club-king', 'club-10', 'heart-queen', 'heart-10'],
      ['spade-ace', 'diamond-ace', 'diamond-jack', 'club-queen', 'club-jack'],
      'heart-king',
      actions: ['close', 'spade-jack', 'next'],
    );
    expect(_face(game, 2, 1), 'diamond-ace');
    expect(_choices(game), unorderedEquals(['heart-queen', 'heart-10']));
  });

  test('the last Schnapsen trick can win despite a lower total', () async {
    final game = await _deal(
      ['club-king', 'heart-10', 'spade-10', 'club-ace', 'club-jack'],
      [
        'club-queen',
        'diamond-king',
        'heart-jack',
        'heart-ace',
        'diamond-queen',
      ],
      'diamond-jack',
    );
    await _playThroughStock(game, 10);
    expect(game.note, contains('You 55 · Computer 65'));
    expect(game.note, contains('You win! 1 game point.'));
  });

  test('the last ten points in Sixty-Six can produce a draw', () async {
    final game = await _deal(
      [
        'club-ace',
        'heart-queen',
        'club-10',
        'diamond-10',
        'heart-9',
        'diamond-king',
      ],
      [
        'spade-jack',
        'spade-ace',
        'spade-10',
        'heart-10',
        'diamond-ace',
        'diamond-jack',
      ],
      'club-9',
    );
    await _playThroughStock(game, 12);
    expect(game.note, contains('You 65 · Computer 65'));
    expect(game.note, contains('Draw. No game points.'));
  });

  test(
    '66 allows an early close or a draw followed by exchanging the nine',
    () async {
      final game = await _deal(
        [
          'heart-9',
          'heart-ace',
          'heart-king',
          'heart-queen',
          'club-jack',
          'diamond-jack',
        ],
        [
          'spade-ace',
          'diamond-ace',
          'club-ace',
          'diamond-king',
          'spade-king',
          'club-king',
        ],
        'heart-10',
      );
      expect(_actions(game), isNot(contains('exchange')));
      await game.tap(1, 3);
      expect(_actions(game), containsAll(['next', 'close']));
      final early = await cardGame('schnapsen', saved: game.stored);
      addTearDown(early.dispose);
      await early.action(1, 'close');
      expect(_choices(early), hasLength(5));
      await early.tap(0, 3);
      await early.action(1, 'next');
      await early.tap(0, 3);
      expect(early.note, isNot(contains('declared 40')));
      await game.action(1, 'next');
      expect(_choices(game), hasLength(6));
      await game.action(1, 'exchange');
      expect(_face(game, 4, 1), 'heart-9');
      expect(_face(game, 0, 3), 'heart-10');
    },
  );

  test(
    '66 gives the defender a last exchange when the computer closes',
    () async {
      final game = await _deal(
        [
          'heart-9',
          'club-10',
          'diamond-jack',
          'diamond-queen',
          'spade-ace',
          'spade-king',
        ],
        [
          'heart-ace',
          'heart-10',
          'heart-king',
          'heart-queen',
          'club-ace',
          'club-9',
        ],
        'heart-jack',
      );
      await game.tap(1, 3);
      await game.action(1, 'next');
      expect(game.note, contains('Computer closed'));
      expect(_actions(game), containsAll(['exchange', 'keep']));
      await game.action(1, 'exchange');
      expect(_face(game, 0, 3), 'heart-jack');
      expect(game.note, contains('Computer declared 40'));
      expect(_choices(game), ['heart-jack']);
      await game.tap(0, 3);
      expect(game.note, contains('Computer wins. 3 game points.'));
    },
  );

  test('an illegal decision history is rejected on load', () async {
    final game = await _deal(
      ['heart-ace', 'heart-10', 'club-jack', 'spade-jack', 'diamond-jack'],
      ['club-ace', 'spade-ace', 'diamond-ace', 'club-10', 'spade-10'],
      'heart-king',
      actions: ['next'],
    );
    expect(game.cards['actions'], isEmpty);
    expect(_choices(game), hasLength(5));
  });

  test(
    'two players see only their own hands and alternate on each card',
    () async {
      final game = await cardGame('schnapsen', ids: [1, 2]);
      addTearDown(game.dispose);
      final deck = game.cards['deck'] as List;
      for (var i = 0; i < 5; i++) {
        expect(_face(game, i, 3), deck[i]);
        expect(_face(game, i, 3, 2), deck[5 + i]);
        expect(_face(game, i, 0), isNull);
        expect(_face(game, i, 0, 2), isNull);
      }
      await game.tap(0, 3, player: 2);
      expect(game.cards['actions'], isEmpty);
      await game.tap(0, 3);
      expect(game.round['turn'], 2);
      expect(_face(game, 2, 1, 2), deck.first);
      final resumed = await cardGame(
        'schnapsen',
        confirmSeats: true,
        saved: game.stored,
        ids: [1, 2],
      );
      addTearDown(resumed.dispose);
      expect(resumed.round['turn'], 2);
      expect(resumed.noteFor(2), contains('Follow with a marked card.'));
      for (var i = 0; i < 30; i++) {
        final turn = resumed.round['turn'] as int;
        if (_actions(resumed, turn).contains('next')) {
          await resumed.action(turn, 'next');
          expect(resumed.round['turn'], turn);
        } else {
          final moves = resumed.toolbars[turn]!.boardHints!.moves!;
          if (moves.isEmpty) break;
          await resumed.move(moves.first[0], 3, 2, 2, player: turn);
        }
      }
      expect([
        resumed.note,
        resumed.noteFor(2),
      ], unorderedEquals([contains('You win!'), contains('Opponent wins.')]));
    },
  );

  test('a declared pair exposes just its mate to the other player', () async {
    final game = await _deal(
      [
        'spade-queen',
        'spade-king',
        'diamond-ace',
        'diamond-jack',
        'heart-king',
      ],
      ['spade-ace', 'club-queen', 'club-10', 'diamond-queen', 'diamond-king'],
      'heart-10',
      humans: 2,
    );
    await game.action(1, 'close');
    await game.tap(0, 3);
    expect(_face(game, 0, 0, 2), 'spade-king');
    expect(_face(game, 1, 0, 2), isNull);
    expect(game.noteFor(2), contains('Opponent declared 20'));
    expect(game.toolbars[2]!.boardHints!.moves!, hasLength(1));
    await game.tap(0, 3, player: 2);
    expect(_actions(game, 2), contains('next'));
    await game.action(2, 'next');
    expect(_face(game, 0, 0, 2), isNull);
    await game.tap(2, 3, player: 2);
    expect(game.note, contains('Opponent declared 20'));
    expect(_choices(game), ['diamond-ace']);
  });

  test('in 66 only the defender can answer the final exchange offer', () async {
    Future<ScriptGame> position(String nine) => _deal(
      [
        'heart-ace',
        'heart-10',
        'heart-king',
        'heart-queen',
        'club-ace',
        'club-9',
      ],
      [
        nine,
        'club-10',
        'diamond-jack',
        'diamond-queen',
        'spade-ace',
        'spade-king',
      ],
      'heart-jack',
      humans: 2,
    );
    final game = await position('heart-9');
    await game.action(1, 'close');
    expect(game.round['turn'], 2);
    expect(game.note, isNot(contains('Last chance')));
    expect(_actions(game, 2), containsAll(['exchange', 'keep']));
    final other = await position('spade-9');
    await other.action(1, 'close');
    expect(other.round['turn'], 2);
    expect(other.note, game.note);
    expect(_actions(other, 2), isNot(contains('exchange')));
    await other.action(2, 'keep');
    expect(other.round['turn'], 1);
    await game.action(1, 'exchange');
    expect(game.round['turn'], 2);
    await game.action(2, 'exchange');
    expect(_face(game, 0, 3, 2), 'heart-jack');
    expect(game.round['turn'], 1);
    await game.tap(2, 3);
    expect(game.round['turn'], 2);
    expect(game.noteFor(2), contains('Opponent declared 40'));
  });
}
