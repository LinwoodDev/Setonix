import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

const _queens = [
  'heart-queen',
  'diamond-queen',
  'club-queen',
  'spade-queen',
  'diamond-7',
  'diamond-9',
];

Future<ScriptGame> _game({
  List<String> hand = const [
    'spade-jack',
    'heart-5',
    'club-5',
    'diamond-5',
    'diamond-2',
    'club-3',
  ],
  List<String> cpu = _queens,
  String starter = 'spade-5',
  List<String> moves = const [],
  List<int> scores = const [0, 0],
  int dealer = 2,
  String variant = 'match',
}) async {
  final game = await cardGame(
    'cribbage',
    saved: {
      'cards': {
        'version': 1,
        'game': 'Cribbage',
        'humans': 1,
        'variant': variant,
        'scores': {},
        'state': {
          'hand': hand,
          'cpu': cpu,
          'starter': starter,
          'moves': moves,
          'dealer': dealer,
          'scores': scores,
        },
      },
    },
  );
  addTearDown(game.dispose);
  return game;
}

Future<void> _play(ScriptGame game) async {
  for (var turn = 0; turn < 4; turn++) {
    final moves = game.toolbars[1]!.boardHints!.moves!;
    if (moves.isEmpty) return;
    await game.tap(moves.first[0], moves.first[1]);
  }
  expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('two players discard privately and resume pegging in turn', () async {
    final game = await cardGame('cribbage', ids: [1, 2]);
    addTearDown(game.dispose);
    final first = game.cards['hand'] as List;
    final second = game.cards['cpu'] as List;
    Iterable<String> faces(ScriptGame table, int player) => table
        .tableFor(player)
        .cells
        .values
        .map((cell) => cell.objects.single.variation)
        .nonNulls;
    expect(faces(game, 1), unorderedEquals(first));
    expect(faces(game, 2), unorderedEquals(second));
    await game.tap(0, 2, player: 2);
    expect(game.cards['moves'], isEmpty);
    await game.tap(0, 2);
    await game.tap(1, 2);
    expect(game.round['turn'], 2);
    expect(faces(game, 1), unorderedEquals(first.skip(2)));
    expect(faces(game, 2), unorderedEquals(second));
    await game.tap(4, 2, player: 2);
    expect(faces(game, 1), unorderedEquals(first.skip(2)));
    await game.tap(5, 2, player: 2);
    final starter = game.cards['starter'];
    expect(faces(game, 1), unorderedEquals([...first.skip(2), starter]));
    expect(faces(game, 2), unorderedEquals([...second.take(4), starter]));
    expect(game.round['turn'], 3 - (game.cards['dealer'] as int));
    final resumed = await cardGame(
      'cribbage',
      ids: [1, 2],
      confirmSeats: true,
      saved: game.stored,
    );
    addTearDown(resumed.dispose);
    expect(resumed.round['turn'], game.round['turn']);
    for (var i = 0; i < 8; i++) {
      final turn = resumed.round['turn'] as int;
      final move = resumed.toolbars[turn]!.boardHints!.moves!.first;
      await resumed.tap(move[0], move[1], player: turn);
    }
    expect(resumed.cards['moves'], hasLength(12));
    for (final player in [1, 2]) {
      expect(resumed.noteFor(player), contains('Count complete'));
      expect(resumed.noteFor(player), contains('**You · Hand**'));
      expect(resumed.tableFor(player).cells, hasLength(13));
    }
    final dealer = resumed.cards['dealer'] as int;
    await resumed.action(2, 'next');
    expect(resumed.cards['moves'], hasLength(12));
    await resumed.action(1, 'next');
    expect(resumed.cards['dealer'], 3 - dealer);
    expect(resumed.cards['moves'], isEmpty);
    expect(faces(resumed, 1), unorderedEquals(resumed.cards['hand']));
    expect(faces(resumed, 2), unorderedEquals(resumed.cards['cpu']));
  });

  test(
    'the starter waits for both discards and the 29 hand survives reload',
    () async {
      final game = await _game();
      GameObject starter() =>
          game.state.table.getCell(const VectorDefinition(7, 0)).objects.single;
      expect(starter().variation, isNull);
      await game.tap(4, 2);
      expect(game.cards['moves'], ['diamond-2']);
      await game.tap(4, 2);
      expect(game.cards['moves'], isEmpty);
      await game.move(4, 2, 7, 2);
      expect(starter().hidden, isTrue);
      await game.tap(5, 2);
      expect(starter().variation, 'spade-5');
      expect(
        game.state.table
            .getCell(VectorDefinition.zero)
            .objects
            .single
            .variation,
        isNull,
      );
      await game.tap(0, 2);
      final restored = await cardGame('cribbage', saved: game.stored);
      addTearDown(restored.dispose);
      expect(restored.note, game.note);
      await _play(restored);
      expect(
        restored.note,
        contains('Fifteens 16 · Pairs 12 · Nobs 1 **+29**'),
      );
      expect(restored.note, contains('**CPU · Crib**'));
      expect(
        restored.state.table.cells.values.where((c) => c.objects.single.hidden),
        isEmpty,
      );
      await restored.action(1, 'next');
      expect(restored.cards['dealer'], 1);
      expect(restored.cards['moves'], isEmpty);
      expect(
        (restored.cards['scores'] as List).first,
        greaterThanOrEqualTo(29),
      );
    },
  );

  test(
    '31 is worth two without an extra point and the other seat leads',
    () async {
      final game = await _game(
        hand: [
          'heart-jack',
          'heart-ace',
          'club-8',
          'diamond-king',
          'diamond-2',
          'club-3',
        ],
        moves: ['diamond-2', 'club-3', 'heart-jack', 'heart-ace'],
      );
      expect(game.note, contains('→ 31 **+2**'));
      expect(game.note, isNot(contains('Last card')));
      expect(game.note, contains('Count 0 / 31'));
      expect(game.toolbars[1]!.boardHints!.moves, hasLength(2));
    },
  );

  test('pegging counts unordered trailing runs and a fifteen', () async {
    final game = await _game(
      cpu: [
        'heart-3',
        'diamond-3',
        'club-3',
        'spade-3',
        'club-8',
        'diamond-10',
      ],
      hand: ['club-5', 'heart-4', 'club-9', 'heart-6', 'heart-7', 'heart-8'],
      moves: ['heart-7', 'heart-8', 'club-5', 'heart-4'],
    );
    expect(game.note, contains('→ 12 run **+3**'));
    expect(game.note, contains('→ 15 **+2**'));
  });

  test('a go leaves only cards fitting under 31 playable', () async {
    final game = await _game(
      hand: [
        'heart-jack',
        'club-4',
        'club-5',
        'diamond-king',
        'diamond-2',
        'club-3',
      ],
      moves: ['diamond-2', 'club-3', 'heart-jack', 'club-5'],
    );
    expect(game.note, contains('CPU · Go'));
    expect(game.note, contains('Count 25 / 31'));
    final before = game.cards;
    await game.tap(1, 2);
    expect(game.cards, before);
    await game.tap(0, 2);
    expect(game.note, contains('You · Last card **+1**'));
    expect(game.note, contains('Count 10 / 31'));
  });

  test(
    'a four-card flush counts in hand but needs the starter in the crib',
    () async {
      final game = await _game(
        hand: [
          'club-2',
          'club-3',
          'club-4',
          'club-5',
          'diamond-2',
          'diamond-3',
        ],
        starter: 'heart-ace',
        moves: ['diamond-2', 'diamond-3'],
        variant: 'single',
      );
      await _play(game);
      final counts = game.note.split('## Rules').first;
      expect(counts, contains('Runs 5 · Flush 4'));
      expect(counts.split('**CPU · Crib**').last, isNot(contains('Flush')));
      expect(
        game.toolbars[1]!.actions.map((a) => a.id),
        isNot(contains('next')),
      );
    },
  );

  test('a double-double run counts all four ways to make the run', () async {
    final game = await _game(
      hand: ['club-3', 'heart-3', 'club-4', 'diamond-4', 'heart-7', 'heart-8'],
      moves: ['heart-7', 'heart-8'],
    );
    await _play(game);
    expect(game.note, contains('Pairs 4 · Runs 12'));
  });

  test('a jack starter immediately wins for the dealer on 119', () async {
    final game = await _game(starter: 'heart-jack', scores: [0, 119]);
    await game.tap(4, 2);
    await game.tap(5, 2);
    expect(game.note, contains('CPU wins.'));
    expect(game.note, contains('CPU 121'));
    expect(game.note, contains('Jack starter **+2**'));
    expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
    expect(game.note, isNot(contains('**CPU · Hand**')));
  });

  test('the nondealer can win before the dealer counts either hand', () async {
    final game = await _game(scores: [100, 0], moves: ['diamond-2', 'club-3']);
    await _play(game);
    expect(game.note, contains('You win!'));
    expect(game.note, contains('**+29**'));
    expect(game.note, isNot(contains('**CPU · Hand**')));
    expect(game.note, isNot(contains('**CPU · Crib**')));
  });

  test('a fresh match alternates dealers until a player reaches 121', () async {
    final game = await cardGame('cribbage');
    addTearDown(game.dispose);
    expect(game.round['variant'], 'match');
    for (var hand = 0; hand < 30; hand++) {
      final dealer = game.cards['dealer'] as int;
      await game.tap(4, 2);
      await game.tap(5, 2);
      await _play(game);
      if (!game.toolbars[1]!.actions.any((action) => action.id == 'next')) {
        expect(game.note, anyOf(contains('You win!'), contains('CPU wins.')));
        final totals = RegExp(r'You (\d+) · CPU (\d+)').firstMatch(game.note)!;
        expect(
          int.parse(totals[1]!) >= 121 || int.parse(totals[2]!) >= 121,
          isTrue,
        );
        return;
      }
      await game.action(1, 'next');
      expect(game.cards['dealer'], 3 - dealer);
    }
    fail('The seeded match did not finish in thirty hands');
  });
}
