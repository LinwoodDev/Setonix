import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

List<List<String>> _hands(
  List<String> south,
  List<String> west, [
  List<String> north = const [],
  List<String> east = const [],
]) {
  final deck = {
    for (final suit in ['club', 'spade', 'heart', 'diamond'])
      for (final rank in ['ace', '10', 'king', 'queen', 'jack', '9', '8', '7'])
        '$suit-$rank',
  };
  final hands = [
    [...south],
    [...west],
    [...north],
    [...east],
  ];
  for (final card in hands.expand((hand) => hand)) {
    expect(deck.remove(card), isTrue);
  }
  for (final hand in hands) {
    while (hand.length < 8) {
      hand.add(deck.first);
      deck.remove(deck.first);
    }
  }
  return hands;
}

int _slot(ScriptGame game, String card) => game
    .tableFor(1)
    .cells
    .entries
    .singleWhere(
      (entry) =>
          entry.key.y == 3 && entry.value.objects.single.variation == card,
    )
    .key
    .x;

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'human seats pass the contract privately and four passes redeal',
    () async {
      const ids = [1, 2, 3, 4];
      final game = await cardGame('schafkopf', ids: ids);
      addTearDown(game.dispose);
      final original = game.cards['hands'] as List;
      await game.action(2, 'wenz');
      expect(game.cards['contract'], isNull);
      for (final (seat, bidder) in ids.indexed) {
        expect(game.round['turn'], bidder);
        final public = game.sharedState.table.cells;
        expect(
          public.keys.where((p) => p.y == 0).map((p) => p.x),
          unorderedEquals([2, 3, 5]),
        );
        for (final cell in public.values) {
          expect(cell.objects.single.hidden, isTrue);
          expect(cell.objects.single.variation, isNull);
        }
        for (final (viewer, player) in ids.indexed) {
          final cells = game.tableFor(player).cells;
          if (player != bidder) {
            expect(cells.keys.every((position) => position.y == 3), isTrue);
          }
          final hand = cells.entries
              .where((cell) => cell.key.y == 3)
              .map((cell) => cell.value.objects.single.variation);
          expect(hand, unorderedEquals(original[viewer] as List));
        }
        expect(game.cards['offer'] ?? 1, seat + 1);
        await game.action(bidder, 'pass');
      }
      expect(game.round['turn'], 1);
      expect(game.cards['contract'], isNull);
      expect(game.cards['hands'], isNot(original));
    },
  );

  test('the called partner stays private until playing the ace', () async {
    final hands = _hands(
      ['spade-8'],
      ['spade-7'],
      ['spade-ace', 'spade-10'],
      ['spade-king'],
    );
    final game = await cardGame(
      'schafkopf',
      confirmSeats: true,
      ids: [1, 2, 3],
      saved: {
        'cards': {
          'version': 1,
          'game': 'Schafkopf',
          'humans': 3,
          'scores': {},
          'state': {'hands': hands},
        },
      },
    );
    addTearDown(game.dispose);
    await game.action(1, 'pass');
    await game.tap(3, 0, player: 2);
    expect(game.cards['declarer'], 2);
    expect(game.round['turn'], 1);
    expect(game.noteFor(1), contains('Partner hidden'));
    expect(game.noteFor(2), contains('Partner hidden'));
    expect(game.noteFor(3), contains('West & North'));
    await game.tap(_slot(game, 'spade-8'), 3);
    expect(game.round['turn'], 2);
    final move = game.toolbars[2]!.boardHints!.moves!.first;
    await game.tap(move[0], 3, player: 2);
    expect(game.round['turn'], 3);
    final forced = game.toolbars[3]!.boardHints!.moves!.single;
    await game.move(forced[0], 3, 3, 2, player: 3);
    final first = (game.cards['tricks'] as List).single;
    expect(first, hasLength(4));
    expect(first[2], 'spade-ace');
    expect(game.noteFor(1), contains('West & North'));
    expect(game.noteFor(2), contains('West & North'));
  });

  test(
    'the final solo trick waits for the last human before scoring',
    () async {
      final game = await cardGame('schafkopf', ids: [1, 2, 3, 4]);
      addTearDown(game.dispose);
      await game.action(1, 'pass');
      await game.action(2, 'wenz');
      expect(game.cards['declarer'], 2);
      for (var trick = 1; trick <= 8; trick++) {
        for (var i = 1; i <= 4; i++) {
          final player = game.round['turn'] as int;
          final move = game.toolbars[player]!.boardHints!.moves!.first;
          await game.tap(move[0], 3, player: player);
          expect((game.cards['tricks'] as List).last, hasLength(i));
          if (trick == 8 && i < 4) {
            expect(
              game.noteFor(player),
              isNot(matches(RegExp('You (win|lose)'))),
            );
          }
        }
        if (trick < 8) await game.action(1, 'next');
      }
      final declarerWon = game.noteFor(2).contains('You win');
      for (final defender in [1, 3, 4]) {
        expect(
          game.noteFor(defender),
          contains(declarerWon ? 'You lose' : 'You win'),
        );
      }
    },
  );

  test('only a missing ace backed by a plain card can be called', () async {
    final game = await cardGame(
      'schafkopf',
      state: {
        'hands': _hands(
          [
            'club-ace',
            'club-7',
            'diamond-queen',
            'diamond-jack',
            'heart-7',
            'heart-king',
            'spade-8',
            'spade-10',
          ],
          ['spade-ace'],
        ),
      },
    );
    addTearDown(game.dispose);
    for (final x in [2, 4, 5]) {
      await game.tap(x, 0);
      expect(game.cards['contract'], isNull);
    }
    await game.tap(3, 0);
    expect(game.cards['contract'], 'spade-ace');
    expect(game.note, contains('Partner hidden'));
    await game.move(_slot(game, 'spade-8'), 3, 3, 2);
    expect((game.cards['tricks'] as List).single[1], 'spade-ace');
    expect(game.note, contains('South & West'));
  });

  test('the called ace must follow and cannot be thrown away', () async {
    for (final called in [true, false]) {
      final game = await cardGame(
        'schafkopf',
        state: {
          'hands': _hands(
            [
              'heart-7',
              'club-ace',
              'club-10',
              'club-king',
              'spade-9',
              'diamond-queen',
              'heart-jack',
              'heart-10',
            ],
            ['club-queen', 'club-7', 'diamond-ace'],
            ['heart-8', 'club-8', 'diamond-7'],
            ['heart-9', 'club-9', 'diamond-8'],
          ),
          'contract': 'club-ace',
          'declarer': 2,
          'tricks': [
            ['heart-7', 'club-queen', 'heart-8', 'heart-9'],
            if (called)
              ['club-7', 'club-8', 'club-9']
            else
              ['diamond-ace', 'diamond-7', 'diamond-8'],
          ],
        },
      );
      addTearDown(game.dispose);
      final ace = _slot(game, 'club-ace');
      final king = _slot(game, 'club-king');
      final before = game.cards;
      await game.tap(called ? king : ace, 3);
      expect(game.cards, before);
      await game.tap(called ? ace : king, 3);
      expect(
        (game.cards['tricks'] as List).last.last,
        called ? 'club-ace' : 'club-king',
      );
    }
  });

  test('Davonlaufen requires four plain cards of the called suit', () async {
    for (final four in [false, true]) {
      final game = await cardGame(
        'schafkopf',
        state: {
          'hands': _hands(
            [
              'club-ace',
              'club-king',
              'club-7',
              four ? 'club-8' : 'club-jack',
              'club-queen',
              'spade-9',
              'heart-9',
              'heart-jack',
            ],
            ['club-10'],
          ),
          'contract': 'club-ace',
          'declarer': 2,
          'tricks': [[]],
        },
      );
      addTearDown(game.dispose);
      await game.tap(_slot(game, 'club-7'), 3);
      final trick = (game.cards['tricks'] as List).single;
      if (four) {
        expect(trick, hasLength(4));
        expect(game.note, contains('Davonlaufen · South'));
      } else {
        expect(trick, isEmpty);
      }
    }
  });

  test('a 60–60 draw belongs to the defenders', () async {
    final tricks = [
      ['club-jack', 'spade-jack', 'club-7', 'club-8'],
      ['diamond-jack', 'heart-jack', 'spade-7', 'spade-8'],
      ['spade-ace', 'spade-king', 'spade-queen', 'spade-10'],
      ['club-10', 'club-king', 'club-queen', 'club-ace'],
      ['heart-ace', 'heart-10', 'heart-king', 'heart-queen'],
      ['diamond-10', 'diamond-ace', 'diamond-king', 'diamond-queen'],
      ['diamond-9', 'diamond-8', 'diamond-7', 'heart-9'],
      ['club-9', 'spade-9', 'heart-7', 'heart-8'],
    ];
    const leads = [0, 0, 1, 1, 0, 0, 1, 1];
    final game = await cardGame(
      'schafkopf',
      state: {
        'hands': [
          for (var seat = 0; seat < 4; seat++)
            [
              for (final (i, trick) in tricks.indexed)
                trick[(seat - leads[i]) % 4],
            ],
        ],
        'contract': 'wenz',
        'declarer': 1,
        'tricks': tricks,
      },
    );
    addTearDown(game.dispose);
    expect(game.note, contains('South **60** – **60** defenders'));
    expect(game.note, contains('You lose'));
  });

  for (final contract in ['wenz', 'solo', 'pass']) {
    test('$contract plays eight tricks and scores all 120 points', () async {
      final game = await cardGame('schafkopf');
      addTearDown(game.dispose);
      if (contract == 'solo') {
        await game.tap(2, 1);
        expect(game.cards['contract'], 'club');
      } else {
        await game.action(1, contract);
        if (contract == 'pass') expect(game.cards['declarer'], isNot(1));
      }
      for (var i = 1; i <= 8; i++) {
        final move = game.toolbars[1]!.boardHints!.moves!.first;
        await game.tap(move[0], move[1]);
        expect((game.cards['tricks'] as List).last, hasLength(4));
        if (i < 8) await game.action(1, 'next');
      }
      final score = RegExp(r'\*\*(\d+)\*\* – \*\*(\d+)\*\* defenders')
          .firstMatch(game.note)!;
      expect(int.parse(score[1]!) + int.parse(score[2]!), 120);
      expect(game.note, matches(RegExp('You (win|lose)')));
      final restored = await cardGame('schafkopf', saved: game.stored);
      addTearDown(restored.dispose);
      expect(restored.note, game.note);
      expect(restored.toolbars[1]!.boardHints!.moves, isEmpty);
    });
  }

  test(
    'Wenz returns queens to their suits and awards Schwarz for a sweep',
    () async {
      final tricks = [
        for (final ranks in [
          ['jack', '7', '8', '9'],
          ['ace', '10', 'king', 'queen'],
        ])
          for (final suit in ['club', 'spade', 'heart', 'diamond'])
            [for (final rank in ranks) '$suit-$rank'],
      ];
      final game = await cardGame(
        'schafkopf',
        state: {
          'hands': [
            for (var i = 0; i < 4; i++) [for (final trick in tricks) trick[i]],
          ],
          'contract': 'wenz',
          'declarer': 1,
          'tricks': tricks,
        },
      );
      addTearDown(game.dispose);
      expect(game.note, contains('You win · Schwarz'));
      expect(game.note, contains('South **120**'));
    },
  );
}
