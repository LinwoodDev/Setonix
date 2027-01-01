import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

final _books = [
  for (final rank in [
    'ace',
    for (var n = 2; n <= 10; n++) '$n',
    'jack',
    'queen',
    'king',
  ])
    [
      for (final suit in ['heart', 'diamond', 'club', 'spade']) '$suit-$rank',
    ],
];

Map<String, dynamic> _eights({
  required List<String> hand,
  required List<String> bot,
  required List<String> stock,
  bool mau = false,
}) {
  final top = mau ? 'heart-9' : 'heart-jack';
  final remaining = {...hand, ...bot, ...stock, top};
  final deck = mau ? [_books.first, ..._books.skip(6)] : _books;
  return {
    'hand': hand,
    'bot': bot,
    'stock': stock,
    'discard': [
      for (final card in deck.expand((book) => book))
        if (!remaining.contains(card)) card,
      top,
    ],
    'suit': 'heart',
    'choosing': false,
  };
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Crazy Eights keeps suit choice and hands private to their seats',
    () async {
      final game = await cardGame(
        'crazy_eights',
        confirmSeats: true,
        ids: [1, 2],
        saved: {
          'cards': {
            'version': 1,
            'game': 'Crazy Eights',
            'humans': 2,
            'scores': {},
            'variant': 'classic',
            'state': _eights(
              hand: ['diamond-8', 'club-5'],
              bot: ['club-2', 'diamond-5'],
              stock: ['spade-ace'],
            ),
          },
        },
      );
      addTearDown(game.dispose);
      String? firstCard(int id) => game
          .tableFor(id)
          .getCell(const VectorDefinition(0, 1))
          .objects
          .single
          .variation;
      expect(firstCard(1), 'diamond-8');
      expect(firstCard(2), 'club-2');
      await game.tap(0, 1);
      await game.action(2, 'heart');
      expect(game.cards['choosing'], isTrue);
      expect(game.round['turn'], 1);
      await game.action(1, 'club');
      expect(game.round['turn'], 2);
      expect(game.cards['bot'], hasLength(2));
      await game.move(0, 1, 3, 0, player: 2);
      expect(firstCard(1), 'club-5');
      expect(firstCard(2), 'diamond-5');
      await game.tap(0, 1);
      expect(game.note, contains('You win'));
      expect(game.noteFor(2), contains('Opponent played the last card'));
    },
  );

  test('Mau-Mau skip and draw penalties apply to the opposite seat', () async {
    final game = await cardGame(
      'crazy_eights',
      confirmSeats: true,
      ids: [1, 2],
      saved: {
        'cards': {
          'version': 1,
          'game': 'Crazy Eights',
          'humans': 2,
          'scores': {},
          'variant': 'mau_mau',
          'state': _eights(
            hand: ['heart-10', 'spade-ace'],
            bot: ['heart-7', 'heart-8', 'heart-queen'],
            stock: ['club-9', 'club-10'],
            mau: true,
          ),
        },
      },
    );
    addTearDown(game.dispose);
    await game.tap(0, 1);
    expect(game.round['turn'], 2);
    await game.tap(0, 1, player: 2);
    expect(game.cards['hand'], ['spade-ace', 'club-10', 'club-9']);
    expect(game.round['turn'], 2);
    await game.tap(0, 1, player: 2);
    expect(game.round['turn'], 2);
    await game.tap(0, 1, player: 2);
    expect(game.noteFor(2), contains('You win'));
  });

  test(
    'Go Fish passes a miss and lets seat two ask again after a catch',
    () async {
      final game = await cardGame(
        'go_fish',
        confirmSeats: true,
        ids: [1, 2],
        saved: {
          'cards': {
            'version': 1,
            'game': 'Go Fish',
            'humans': 2,
            'scores': {},
            'state': {
              'hand': ['heart-jack', 'heart-king'],
              'bot': ['diamond-king'],
              'stock': [
                'club-king',
                'spade-king',
                'club-jack',
                'spade-jack',
                'diamond-jack',
                ..._books[11],
              ],
              'books': _books.sublist(0, 5),
              'botBooks': _books.sublist(5, 10),
              'log': '',
            },
          },
        },
      );
      addTearDown(game.dispose);
      await game.tap(0, 1);
      expect(game.cards['hand'], contains('spade-queen'));
      expect(game.round['turn'], 2);
      expect(game.noteFor(2), isNot(contains('Q♠')));
      final before = game.cards;
      await game.tap(0, 1);
      expect(game.cards, before);
      await game.tap(0, 1, player: 2);
      expect(game.round['turn'], 2);
      expect(game.cards['bot'], ['diamond-king', 'heart-king']);
      expect(game.note, contains('Player 2 asked for kings and took 1'));
      expect(
        game
            .tableFor(2)
            .getCell(const VectorDefinition(1, 1))
            .objects
            .single
            .variation,
        'heart-king',
      );
    },
  );

  test(
    'Mau-Mau deals five cards each and keeps its rules on a new deal',
    () async {
      final game = await cardGame('crazy_eights');
      addTearDown(game.dispose);
      expect(game.round['variant'], 'classic');
      await game.action(1, 'rules');
      final dialog = game.state.dialogs.single;
      await game.event(
        DialogCloseRequest(dialog.id, GameDialogValue(const {}, 'mau_mau')),
        1,
      );
      expect(game.round['variant'], 'mau_mau');
      expect(game.cards['hand'], hasLength(5));
      expect(game.cards['bot'], hasLength(5));
      expect(game.cards['stock'], hasLength(21));
      expect(game.note, contains('Mau-Mau'));
      await game.action(1, 'new_deal');
      final restored = await cardGame('crazy_eights', saved: game.stored);
      addTearDown(restored.dispose);
      expect(restored.round['variant'], 'mau_mau');
      expect(restored.cards, game.cards);
    },
  );

  test('Mau-Mau sevens draw two, eights skip and jacks call a suit', () async {
    final game = await cardGame(
      'crazy_eights',
      saved: {
        'cards': {
          'version': 1,
          'game': 'Crazy Eights',
          'humans': 1,
          'scores': {},
          'variant': 'mau_mau',
          'state': _eights(
            hand: ['heart-7', 'heart-8', 'diamond-jack', 'club-king'],
            bot: ['diamond-10', 'spade-ace'],
            stock: ['club-9', 'club-10'],
            mau: true,
          ),
        },
      },
    );
    addTearDown(game.dispose);
    await game.tap(0, 1);
    expect(game.cards['stock'], isEmpty);
    expect(game.cards['bot'], hasLength(4));
    await game.tap(0, 1);
    expect(game.cards['bot'], hasLength(4));
    expect(game.cards['choosing'], isFalse);
    await game.tap(0, 1);
    expect(game.cards['choosing'], isTrue);
    await game.action(1, 'club');
    expect((game.cards['discard'] as List).last, 'club-10');
    await game.tap(0, 1);
    expect(game.note, contains('You win'));
  });

  test('Crazy Eights waits for a valid suit choice across a save', () async {
    final game = await cardGame(
      'crazy_eights',
      state: _eights(
        hand: ['diamond-8', 'club-5'],
        bot: ['club-2', 'diamond-5'],
        stock: ['spade-ace'],
      ),
    );
    addTearDown(game.dispose);
    final before = game.cards;
    await game.tap(1, 1);
    await game.action(1, 'draw');
    await game.move(0, 1, 0, 0);
    expect(game.cards, before);
    await game.move(0, 1, 3, 0);
    expect(game.cards['choosing'], isTrue);
    expect(game.cards['bot'], before['bot']);

    final resumed = await cardGame('crazy_eights', saved: game.stored);
    addTearDown(resumed.dispose);
    await resumed.action(1, 'joker');
    await resumed.tap(0, 1);
    expect(resumed.cards, game.cards);
    await resumed.action(1, 'club');
    expect(resumed.cards['choosing'], isFalse);
    expect(resumed.cards['bot'], ['diamond-5']);
    expect((resumed.cards['discard'] as List).last, 'club-2');
    await resumed.tap(0, 1);
    expect(resumed.note, contains('You win'));
    expect(resumed.cards['hand'], isEmpty);
  });

  test('Crazy Eights draws once and scores a blocked deal', () async {
    final game = await cardGame(
      'crazy_eights',
      state: _eights(
        hand: ['spade-2'],
        bot: ['diamond-king'],
        stock: ['club-3'],
      ),
    );
    addTearDown(game.dispose);
    for (final x in [0, 7]) {
      final back = game.state.table
          .getCell(VectorDefinition(x, 0))
          .objects
          .single;
      expect(back.hidden, isTrue);
      expect(back.variation, isNull);
    }
    await game.tap(0, 0);
    expect(game.cards['hand'], ['spade-2', 'club-3']);
    expect(game.note, contains('You 5 · Computer 10'));
    expect(game.note, contains('You win'));
    final finished = game.cards;
    await game.action(1, 'pass');
    expect(game.cards, finished);
  });

  test(
    'Go Fish keeps the turn on a matching draw and lets the bot fish on a miss',
    () async {
      final game = await cardGame(
        'go_fish',
        state: {
          'hand': ['heart-jack'],
          'bot': ['diamond-king', 'heart-king'],
          'stock': [
            'club-king',
            'spade-king',
            'club-jack',
            'spade-jack',
            ..._books[11],
            'diamond-jack',
          ],
          'books': _books.sublist(0, 5),
          'botBooks': _books.sublist(5, 10),
          'log': '',
        },
      );
      addTearDown(game.dispose);
      final before = game.cards;
      await game.tap(0, 0);
      await game.tap(1, 0);
      await game.move(0, 1, 0, 0);
      expect(game.cards, before);
      await game.tap(0, 1);
      expect(
        game.cards['hand'],
        unorderedEquals(['heart-jack', 'diamond-jack']),
      );
      expect(game.cards['bot'], before['bot']);
      await game.tap(0, 1);
      expect(game.cards['bot'], contains('club-queen'));
      expect(game.cards['hand'], contains('spade-queen'));
      expect(game.note, contains('Computer asked for kings'));
      expect(game.note, isNot(contains('club-queen')));
    },
  );

  test(
    'Go Fish collects every matching card and ends on the seventh book',
    () async {
      final game = await cardGame(
        'go_fish',
        state: {
          'hand': ['heart-king'],
          'bot': _books.last.sublist(1),
          'stock': [],
          'books': _books.sublist(0, 6),
          'botBooks': _books.sublist(6, 12),
          'log': '',
        },
      );
      addTearDown(game.dispose);
      await game.tap(0, 1);
      final books = game.cards['books'] as List;
      expect(books, hasLength(7));
      expect(books.last, unorderedEquals(_books.last));
      expect(game.cards['bot'], isEmpty);
      expect(game.note, contains('You won'));
      expect(game.toolbars[1]!.actions.map((action) => action.id), [
        'players',
        'new_deal',
      ]);
    },
  );
}
