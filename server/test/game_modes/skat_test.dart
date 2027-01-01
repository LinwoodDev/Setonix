import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

const _forehand = [
  'club-jack',
  'spade-jack',
  'heart-jack',
  'diamond-jack',
  'club-ace',
  'club-10',
  'club-king',
  'club-queen',
  'club-9',
  'club-8',
];

// Deal three cards per player, two into the Skat, then packets of four and three.
Future<ScriptGame> _deal({
  String variant = 'forehand',
  List<String> forehand = _forehand,
  List<String> actions = const [],
  int humans = 1,
}) async {
  const skat = ['club-7', 'diamond-ace'];
  final rest = [
    for (final suit in ['club', 'spade', 'heart', 'diamond'])
      for (final rank in ['ace', '10', 'king', 'queen', 'jack', '9', '8', '7'])
        '$suit-$rank',
  ]..removeWhere((c) => forehand.contains(c) || skat.contains(c));
  final hands = [
    forehand,
    for (var start = 0; start < 2; start++)
      [for (var i = start; i < rest.length; i += 2) rest[i]],
  ];
  final deck = [
    for (final hand in hands) ...hand.take(3),
    ...skat,
    for (final hand in hands) ...hand.skip(3).take(4),
    for (final hand in hands) ...hand.skip(7),
  ];
  final game = await cardGame(
    'skat',
    confirmSeats: humans > 1,
    ids: [for (var i = 1; i <= humans; i++) i],
    saved: {
      'cards': {
        'version': 1,
        'game': 'Skat',
        'variant': variant,
        'humans': humans,
        'scores': {},
        'state': {'deck': deck, 'actions': actions},
      },
    },
  );
  addTearDown(game.dispose);
  return game;
}

List<String> _actions(ScriptGame game, [int player = 1]) =>
    game.toolbars[player]!.actions.map((action) => action.id).toList();

String? _face(ScriptGame game, int player, int x, int y) => game
    .tableFor(player)
    .getCell(VectorDefinition(x, y))
    .objects
    .singleOrNull
    ?.variation;

Future<void> _winAuction(ScriptGame game) async {
  for (var i = 0; i < 80; i++) {
    final options = _actions(game);
    if (options.contains('take')) return;
    await game.action(1, options.contains('hold') ? 'hold' : 'bid');
  }
  fail('Could not win the auction. ${game.note}');
}

Future<void> _finish(ScriptGame game) async {
  for (var i = 0; i < 21; i++) {
    if (_actions(game).contains('next')) {
      await game.action(1, 'next');
    } else {
      final moves = game.toolbars[1]!.boardHints!.moves!;
      if (moves.isEmpty) return;
      final first = moves.first;
      await game.move(first[0], first[1], 2, 2);
    }
  }
  fail('Deal did not finish. ${game.note}');
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Skat deals 32 different cards and protects the two face-down cards',
    () async {
      final game = await cardGame('skat');
      addTearDown(game.dispose);
      final deck = (game.cards['deck'] as List).cast<String>();
      expect(deck.toSet(), hasLength(32));
      expect(deck, everyElement(matches(r'-(7|8|9|10|jack|queen|king|ace)$')));
      final table = game.tableFor(1);
      expect(table.cells, hasLength(12));
      for (final x in [4, 5]) {
        final card = table.getCell(VectorDefinition(x, 0)).objects.single;
        expect(card.hidden, isTrue);
        expect(card.variation, isNull);
      }
      final before = game.cards;
      await game.action(1, 'take');
      await game.tap(1, 3);
      expect(game.cards, before);
    },
  );

  test(
    'pickup and two discards survive reload and count towards suit value',
    () async {
      final game = await _deal();
      await _winAuction(game);
      await game.action(1, 'take');
      expect(game.tableFor(1).cells, hasLength(12));
      await game.tap(4, 4);
      await game.tap(4, 4);
      expect(_actions(game), contains('change'));
      await game.action(1, 'change');
      await game.tap(4, 4);
      await game.tap(4, 4);
      final resumed = await cardGame('skat', saved: game.stored);
      addTearDown(resumed.dispose);
      expect(resumed.cards, game.cards);
      await resumed.action(1, 'club');
      expect(resumed.note, contains('Clubs'));
      await _finish(resumed);
      expect(resumed.note, contains('You win!'));
      expect(resumed.note, contains('120 points'));
      expect(resumed.note, contains('With 11'));
      expect(resumed.note, contains('Declarer score · 168'));
    },
  );

  test(
    'Grand Hand ouvert counts all four jacks and requires every trick',
    () async {
      final game = await _deal();
      await _winAuction(game);
      await game.action(1, 'hand');
      await game.action(1, 'grand');
      await game.action(1, 'open');
      expect(game.note, contains('Grand Hand · Ouvert'));
      await _finish(game);
      expect(game.note, contains('Declarer score · 264'));
    },
  );

  test(
    'Null Hand ends immediately on taking a trick and doubles the loss',
    () async {
      final game = await _deal();
      await _winAuction(game);
      await game.action(1, 'hand');
      expect(_actions(game), contains('null'));
      await game.action(1, 'null');
      await game.tap(0, 3); // Ace of clubs, unbeatable in Null.
      expect(game.note, contains('You lose.'));
      expect(game.note, contains('Declarer score · -70'));
      expect(_actions(game), isNot(contains('next')));
    },
  );

  test(
    'middlehand may pass and must follow trumps with an off-suit jack',
    () async {
      final game = await _deal(
        variant: 'middlehand',
        forehand: [..._forehand.where((c) => c != 'diamond-jack'), 'spade-ace'],
      );
      expect(game.note, contains('Bid 18'));
      await game.action(1, 'bid');
      expect(game.note, contains('Bid 20'));
      await game.action(1, 'pass');
      expect(game.note, contains('Declarer · Right'));
      final moves = game.toolbars[1]!.boardHints!.moves!;
      expect(moves, hasLength(1));
      final source = VectorDefinition(moves.single[0], moves.single[1]);
      expect(
        game.tableFor(1).getCell(source).objects.single.variation,
        'diamond-jack',
      );
      final before = game.cards;
      await game.tap(1, 3);
      expect(game.cards, before);
      await _finish(game);
      expect(game.note, contains('Declarer score'));
    },
  );

  test('forehand can pass when neither opponent bids', () async {
    final game = await _deal();
    expect(game.note, contains('Left passed · Right passed'));
    await game.action(1, 'pass');
    expect(game.note, contains('All passed. No score.'));
    expect(_actions(game), isNot(contains('take')));
  });

  test(
    'rearhand overbid rounds up to a multiple of the declared game',
    () async {
      final game = await _deal(variant: 'rearhand');
      await _winAuction(game);
      final bid = int.parse(RegExp(r'Bid (\d+)').firstMatch(game.note)![1]!);
      expect(bid, greaterThan(132));
      await game.action(1, 'take');
      await game.tap(4, 4);
      await game.tap(4, 4);
      expect(_actions(game), isNot(contains('null')));
      await game.action(1, 'heart');
      await _finish(game);
      expect(game.note, contains('You lose. Overbid.'));
      expect(
        game.note,
        contains('Declarer score · ${-20 * (bid / 10).ceil()}'),
      );
    },
  );

  test('invalid saved actions cause a fresh deal', () async {
    final game = await _deal(actions: ['next']);
    expect(game.cards['actions'], isEmpty);
    expect(_actions(game), contains('pass'));
  });

  test(
    'three humans bid, privately discard, resume and play every seat',
    () async {
      // Seat 2 has all four jacks and every club except the seven in the Skat.
      final game = await _deal(variant: 'rearhand', humans: 3);
      expect(game.round['turn'], 3);
      expect(_face(game, 2, 0, 3), 'club-jack');
      final hands = {
        for (final player in [1, 2, 3])
          for (var i = 0; i < 10; i++) _face(game, player, i % 6, 3 + i ~/ 6),
      };
      expect(hands, hasLength(30));
      expect(hands, isNot(contains(null)));
      await game.action(1, 'bid');
      expect(game.cards['actions'], isEmpty);
      await game.action(3, 'bid');
      expect(game.round['turn'], 2);
      await game.action(2, 'hold');
      await game.action(3, 'pass');
      expect(game.round['turn'], 1);
      await game.action(1, 'pass');
      await game.action(2, 'take');
      expect(_face(game, 2, 4, 4), 'club-7');
      expect(_face(game, 2, 5, 4), 'diamond-ace');
      expect(game.noteFor(2), contains('Tap a card to put it in the Skat'));
      for (final defender in [1, 3]) {
        expect(_face(game, defender, 4, 4), isNull);
        expect(
          game.noteFor(defender),
          isNot(contains('Tap a card to put it in the Skat')),
        );
        expect(_actions(game, defender), isNot(contains('change')));
      }
      await game.tap(4, 4, player: 2);
      await game.tap(4, 4, player: 2);
      expect(_face(game, 2, 4, 0), 'club-7');
      expect(_face(game, 1, 4, 0), isNull);
      expect(_face(game, 3, 5, 0), isNull);
      final resumed = await cardGame(
        'skat',
        confirmSeats: true,
        saved: game.stored,
        ids: [1, 2, 3],
      );
      addTearDown(resumed.dispose);
      expect(resumed.round['turn'], 2);
      await resumed.action(2, 'club');
      for (var trick = 0; trick < 10; trick++) {
        if (trick > 0) await resumed.action(2, 'next');
        for (final player in [2, 3, 1]) {
          expect(resumed.round['turn'], player);
          final move = resumed.toolbars[player]!.boardHints!.moves!.first;
          await resumed.move(move[0], move[1], 2, 2, player: player);
        }
      }
      expect(resumed.note, contains('You lose.'));
      expect(resumed.noteFor(2), contains('You win!'));
      expect(resumed.noteFor(3), contains('You lose.'));
      expect(resumed.noteFor(2), contains('Declarer score · 168'));
    },
  );

  test(
    'two humans see an ouvert hand and the third seat plays automatically',
    () async {
      final game = await _deal(humans: 2);
      await game.action(2, 'pass');
      expect(game.round['turn'], 1);
      await game.action(1, 'bid');
      await game.action(1, 'hand');
      await game.action(1, 'grand');
      expect(game.noteFor(2), isNot(contains('Open hand')));
      await game.action(1, 'open');
      expect(game.noteFor(2), contains('Open hand · J♣'));
      await game.tap(0, 3);
      expect(game.round['turn'], 2);
      expect(_face(game, 2, 3, 1), 'club-jack');
      expect(game.noteFor(2), isNot(contains('J♣')));
      await game.tap(0, 3, player: 2);
      expect(_face(game, 1, 3, 1), isNotNull);
      expect(_actions(game), contains('next'));
    },
  );
}
