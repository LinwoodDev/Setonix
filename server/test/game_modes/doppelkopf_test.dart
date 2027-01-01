import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

// Each record gives the leader and cards in play order. Fill unused slots
// from the remaining double deck so every fixture can be replayed as a save.
Map<String, dynamic> _position(
  List<(String, String)> tricks, {
  List<String> south = const [],
  List<String> west = const [],
}) {
  const suits = {'C': 'club', 'S': 'spade', 'H': 'heart', 'D': 'diamond'};
  const ranks = {'A': 'ace', 'K': 'king', 'Q': 'queen', 'J': 'jack'};
  final deck = [
    for (final suit in suits.values)
      for (final rank in [...ranks.values, '9', '10']) ...[
        '$suit-$rank',
        '$suit-$rank',
      ],
  ];
  final hands = List.generate(4, (_) => <String>[]);
  String take(int seat, String code) {
    final rank = code.substring(1);
    final card = '${suits[code[0]]}-${ranks[rank] ?? rank}';
    expect(deck.remove(card), isTrue);
    hands[seat].add(card);
    return card;
  }

  for (final card in south) {
    take(0, card);
  }
  for (final card in west) {
    take(1, card);
  }
  final plays = [
    for (final (leader, cards) in tricks)
      [
        for (final (i, code) in cards.split(' ').indexed)
          take(('SWNE'.indexOf(leader) + i) % 4, code),
      ],
  ];
  for (final hand in hands) {
    while (hand.length < 12) {
      hand.add(deck.removeLast());
    }
  }
  return {'deal': hands, 'tricks': plays};
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('four people see their own hand and each play once per trick', () async {
    const ids = [1, 5, 7, 9];
    final game = await cardGame('doppelkopf', ids: ids);
    addTearDown(game.dispose);
    final hands = (game.cards['deal'] as List).cast<List>();
    for (final (seat, player) in ids.indexed) {
      final cards = game
          .tableFor(player)
          .cells
          .values
          .expand((cell) => cell.objects)
          .map((card) => card.variation);
      expect(cards, unorderedEquals(hands[seat]));
      final name = ['South', 'West', 'North', 'East'][seat];
      expect(game.noteFor(player), contains('You are **$name**'));
    }
    final initial = game.cards;
    await game.tap(0, 3, player: 5);
    expect(game.cards, initial);

    for (var trick = 1; trick <= 12; trick++) {
      final leader = ids.indexOf(game.round['turn'] as int);
      for (var i = 0; i < 4; i++) {
        final player = ids[(leader + i) % 4];
        expect(game.round['turn'], player);
        final move = game.toolbars[player]!.boardHints!.moves!.first;
        await game.move(move[0], move[1], 3, 2, player: player);
        expect((game.cards['tricks'] as List).last, hasLength(i + 1));
        if (trick == 1 && i == 0) {
          final card = (game.cards['tricks'] as List).first.first;
          // South appears at the bottom at home and to West's right.
          for (final (viewer, position) in [
            (1, const VectorDefinition(3, 2)),
            (5, const VectorDefinition(4, 1)),
          ]) {
            expect(
              game.tableFor(viewer).getCell(position).objects.single.variation,
              card,
            );
          }
          final restored = await cardGame(
            'doppelkopf',
            confirmSeats: true,
            ids: ids,
            saved: game.stored,
          );
          addTearDown(restored.dispose);
          expect(restored.round['turn'], 5);
          expect(restored.cards, game.cards);
        }
      }
      if (trick < 12) await game.action(1, 'next');
    }
    final results = ids.map(game.noteFor).toList();
    expect(results, everyElement(matches(RegExp('You (win|lose)'))));
    expect(results.any((note) => note.contains('You win')), isTrue);
    expect(results.any((note) => note.contains('You lose')), isTrue);
  });

  test('only the holder of the other queen can infer both teams', () async {
    final state = _position([('S', 'CQ SQ HQ DQ')], west: ['CQ']);
    final game = await cardGame(
      'doppelkopf',
      confirmSeats: true,
      ids: [1, 2, 3, 4],
      saved: {
        'cards': {
          'version': 1,
          'game': 'Doppelkopf',
          'variant': 'classic',
          'humans': 4,
          'scores': {},
          'state': state,
        },
      },
    );
    addTearDown(game.dispose);
    expect(game.noteFor(1), contains('You play **Re**'));
    expect(game.noteFor(2), contains('**Re** · South & West'));
    for (final player in [3, 4]) {
      expect(game.noteFor(player), contains('You play **Kontra**'));
      expect(game.noteFor(player), isNot(contains('South & West')));
    }
  });

  test(
    'two people play before the other two seats respond automatically',
    () async {
      final game = await cardGame('doppelkopf', ids: [1, 2]);
      addTearDown(game.dispose);
      await game.tap(0, 3);
      expect((game.cards['tricks'] as List).single, hasLength(1));
      expect(game.round['turn'], 2);
      final move = game.toolbars[2]!.boardHints!.moves!.first;
      await game.tap(move[0], move[1], player: 2);
      expect((game.cards['tricks'] as List).single, hasLength(4));
      expect(game.round['turn'], 1);
    },
  );

  test(
    'both double decks play through to 240 points and survive reload',
    () async {
      final game = await cardGame('doppelkopf');
      addTearDown(game.dispose);
      for (final count in [12, 10]) {
        if (count == 10) {
          final summary = game.state.dialogs.single;
          expect(summary.metrics['Moves'], '12');
          await game.event(
            DialogCloseRequest(summary.id, GameDialogValue(const {}, 'view')),
            1,
          );
          expect(game.state.dialogs, isEmpty);
          await game.action(1, 'rules');
          await game.event(
            DialogCloseRequest(
              game.state.dialogs.single.id,
              GameDialogValue(const {}, 'short'),
            ),
            1,
          );
        }
        expect(game.round['variant'], count == 12 ? 'classic' : 'short');
        final hands = (game.cards['deal'] as List).cast<List>();
        expect(hands, everyElement(hasLength(count)));
        final cards = hands.expand((hand) => hand).toList();
        expect(cards.toSet(), hasLength(count * 2));
        for (final card in cards.toSet()) {
          expect(cards.where((value) => value == card), hasLength(2));
        }
        expect(cards.contains('club-9'), count == 12);
        expect(game.tableFor(1).cells, hasLength(count));
        for (var trick = 1; trick <= count; trick++) {
          final move = game.toolbars[1]!.boardHints!.moves!.first;
          await game.tap(move[0], move[1]);
          expect((game.cards['tricks'] as List).last, hasLength(4));
          expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
          if (trick < count) await game.action(1, 'next');
        }
        final score = RegExp(r'Re (\d+) – (\d+) Kontra').firstMatch(game.note)!;
        expect(int.parse(score[1]!) + int.parse(score[2]!), 240);
        final restored = await cardGame('doppelkopf', saved: game.stored);
        addTearDown(restored.dispose);
        await restored.action(1, 'next');
        expect(restored.round, game.round);
        expect(restored.note, game.note);
      }
    },
  );

  test(
    'the led jack requires trump, even with a plain heart in hand',
    () async {
      final state = _position(
        [('S', 'C9 CA CK C10'), ('W', 'HJ D9 DQ')],
        south: ['HA', 'H10', 'CQ'],
      );
      final game = await cardGame('doppelkopf', state: state);
      addTearDown(game.dispose);
      expect(game.note, contains('Follow trump'));
      expect(game.note, contains('You play **Re**'));
      expect(game.note, isNot(contains('**Re** · ')));
      await game.tap(0, 3);
      await game.move(0, 3, 3, 2);
      expect(game.cards, state);
      await game.move(1, 3, 3, 2);
      expect(game.note, contains('South takes 15 points'));
      await game.action(1, 'next');
      expect(game.note, contains('South leads'));
    },
  );

  test(
    'the first ten of hearts wins and the first other winner joins Re',
    () async {
      final game = await cardGame(
        'doppelkopf',
        state: _position(
          [('S', 'H10 H10 D9 DK'), ('S', 'CQ SQ HQ DQ'), ('S', 'D9 SJ CJ DJ')],
          south: ['CQ'],
        ),
      );
      addTearDown(game.dispose);
      expect(game.note, contains('**Re** · South & North'));
      expect(game.note, contains('South 36 · West 0 · North 6 · East 0'));
    },
  );

  test(
    'a Hochzeit holder winning all first three tricks plays alone',
    () async {
      final game = await cardGame(
        'doppelkopf',
        state: _position([
          ('S', 'H10 H10 D9 DK'),
          ('S', 'CQ SQ HQ DQ'),
          ('S', 'CQ SQ HQ DQ'),
        ]),
      );
      addTearDown(game.dispose);
      expect(game.note, contains('**Re solo** · South'));
      expect(game.note, contains('South 48'));
    },
  );

  test(
    'Kontra wins 120–120 and invalid trick histories are discarded',
    () async {
      final state = _position([
        ('S', 'SJ H10 D9 SQ'),
        ('W', 'CQ CQ DA DJ'),
        ('W', 'DJ CJ D10 DK'),
        ('N', 'D9 HQ SQ DA'),
        ('S', 'H10 HQ DQ D10'),
        ('S', 'DQ DK CJ SJ'),
        ('S', 'CA C9 CK C9'),
        ('S', 'C10 C10 CA CK'),
        ('N', 'S10 S9 SK SA'),
        ('W', 'S10 SK SA S9'),
        ('E', 'HK HA H9 HA'),
        ('S', 'H9 HK HJ HJ'),
      ]);
      final game = await cardGame('doppelkopf', state: state);
      addTearDown(game.dispose);
      expect(game.note, contains('**Re** · West & North'));
      expect(game.note, contains('You win · Re 120 – 120 Kontra'));

      // South cannot lead a plain ace when the saved rest of the trick
      // shows other seats declining to follow despite holding clubs.
      (state['tricks'] as List).first[0] = 'club-ace';
      final invalid = await cardGame('doppelkopf', state: state);
      addTearDown(invalid.dispose);
      expect(invalid.cards['tricks'], [[]]);
    },
  );
}
