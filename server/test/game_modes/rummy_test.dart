import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

const _gin = [
  'heart-ace',
  'heart-2',
  'heart-3',
  'heart-4',
  'heart-5',
  'diamond-3',
  'club-3',
  'spade-3',
  'club-7',
  'club-8',
];

const _defender = [
  'heart-6',
  'heart-7',
  'heart-8',
  'club-10',
  'diamond-2',
  'spade-5',
  'spade-6',
  'spade-7',
  'spade-8',
  'spade-9',
];

const _knock = [
  'heart-3',
  'heart-4',
  'heart-5',
  'club-7',
  'club-8',
  'diamond-queen',
  'spade-queen',
  'club-queen',
  'diamond-6',
  'diamond-10',
];

Future<ScriptGame> _rummy(
  String variant,
  Map<String, dynamic> state, {
  int humans = 1,
}) => cardGame(
  'rummy',
  confirmSeats: humans > 1,
  ids: [for (var seat = 1; seat <= humans; seat++) seat],
  saved: {
    'cards': {
      'version': 1,
      'game': 'Rummy',
      'humans': humans,
      'scores': {},
      'variant': variant,
      'state': state,
    },
  },
);

final _deck = [
  for (final suit in ['heart', 'diamond', 'club', 'spade'])
    for (final rank in [
      'ace',
      for (var n = 2; n <= 10; n++) '$n',
      'jack',
      'queen',
      'king',
    ])
      '$suit-$rank',
];

Map<String, dynamic> _deal(
  List<String> hand,
  List<String> bot, {
  int stock = 31,
}) {
  const upcard = 'club-9';
  final used = {...hand, ...bot, upcard};
  final rest = _deck.where((card) => !used.contains(card));
  return {
    'hand': hand,
    'bot': bot,
    'stock': rest.take(stock).toList(),
    'discard': [...rest.skip(stock), upcard],
    'first': stock == 31,
  };
}

Map<String, dynamic> _openDeal({bool german = false}) {
  final hand = german
      ? [
          'heart-10',
          'heart-jack',
          'heart-queen',
          'diamond-4',
          'heart-4',
          'joker-red',
          'heart-king',
          'heart-ace',
          'diamond-4',
          'joker-mixed',
          'club-queen',
          'club-king',
          'spade-ace',
        ]
      : _gin;
  final bot = german
      ? [..._defender, 'spade-queen', 'club-3', 'spade-king']
      : _defender;
  final stock = [
    for (var i = 0; i < (german ? 2 : 1); i++) ...[
      ..._deck,
      if (german) ...['joker-red', 'joker-black', 'joker-mixed'],
    ],
  ];
  for (final card in [...hand, ...bot, 'club-9']) {
    expect(stock.remove(card), isTrue);
  }
  return {
    'hand': hand,
    'bot': bot,
    'stock': stock,
    'discard': ['club-9'],
    'opened': !german,
    'botOpened': !german,
    'groups': [],
    'picked': [],
    'staged': [],
    'drawn': false,
  };
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'Classic Rummy shares melds but only the active seat can discard',
    () async {
      final game = await _rummy('classic', _openDeal(), humans: 2);
      addTearDown(game.dispose);
      await game.action(1, 'take');
      for (final i in [0, 1, 2]) {
        await game.tap(i, 1);
      }
      expect(game.noteFor(2), isNot(contains('A♥ 2♥ 3♥')));
      await game.action(1, 'meld');
      expect(game.noteFor(2), contains('A♥ 2♥ 3♥'));
      await game.tap(0, 1);
      await game.action(1, 'discard');
      expect(game.round['turn'], 2);
      expect(game.cards['bot'], _defender);
      await game.action(2, 'take');
      await game.tap(3, 2, player: 2);
      await game.action(2, 'add_1');
      expect(game.note, contains('A♥ 2♥ 3♥ 4♥'));
      await game.tap(0, 1, player: 2);
      await game.action(1, 'discard');
      expect(game.round['turn'], 2);
      await game.action(2, 'discard');
      expect(game.round['turn'], 1);
      expect(game.cards['bot'], hasLength(9));
    },
  );

  test('Rommé pending opening and target remain private to seat two', () async {
    final state = _openDeal(german: true)..['actor'] = 2;
    final first = state['hand'];
    state['hand'] = state['bot'];
    state['bot'] = first;
    final game = await _rummy('romme', state, humans: 2);
    addTearDown(game.dispose);
    await game.action(2, 'take');
    for (var i = 0; i < 3; i++) {
      await game.tap(i, 1, player: 2);
    }
    await game.action(2, 'meld');
    expect(game.noteFor(2), contains('30 / 40'));
    expect(game.note, isNot(contains('30 / 40')));
    final resumed = await cardGame(
      'rummy',
      ids: [1, 2],
      confirmSeats: true,
      saved: game.stored,
    );
    addTearDown(resumed.dispose);
    expect(resumed.round['turn'], 2);
    for (var i = 3; i < 6; i++) {
      await resumed.tap(i, 1, player: 2);
    }
    await resumed.action(2, 'meld');
    expect(resumed.cards['opened'], isFalse);
    expect(resumed.cards['botOpened'], isTrue);
    expect(resumed.note, contains('10♥ J♥ Q♥'));
  });

  test(
    'Gin offers the upcard to seat two and hides the discard preview',
    () async {
      final game = await _rummy('gin', _deal(_defender, _gin), humans: 2);
      addTearDown(game.dispose);
      await game.action(1, 'pass');
      expect(game.round['turn'], 2);
      await game.action(2, 'take');
      await game.tap(4, 1, player: 2);
      expect(game.noteFor(2), contains('After discard'));
      expect(game.note, isNot(contains('After discard')));
      const first = VectorDefinition(0, 1);
      expect(
        game.tableFor(1).getCell(first).objects.single.variation,
        'heart-6',
      );
      expect(
        game.tableFor(2).getCell(first).objects.single.variation,
        'heart-ace',
      );
      final resumed = await cardGame(
        'rummy',
        ids: [1, 2],
        confirmSeats: true,
        saved: game.stored,
      );
      addTearDown(resumed.dispose);
      await resumed.action(2, 'knock');
      expect(resumed.noteFor(2), contains('Gin · You win 37 points'));
      expect(resumed.note, contains('Gin · Opponent wins 37 points'));
    },
  );

  test('Gin cancels a discard preview on a second tap', () async {
    final game = await _rummy('gin', _deal(_gin, _defender));
    addTearDown(game.dispose);
    await game.action(1, 'take');
    const five = VectorDefinition(4, 1);
    final before = game.cards;
    expect(game.toolbars[1]!.boardHints!.markerAt(five), 'move');
    await game.tap(4, 1);
    expect(game.toolbars[1]!.boardHints!.markerAt(five), 'selection');
    expect(game.note, contains('After discard'));
    await game.tap(4, 1);
    expect(game.toolbars[1]!.boardHints!.markerAt(five), 'move');
    expect(game.note, isNot(contains('After discard')));
    await game.action(1, 'knock');
    await game.action(1, 'discard');
    expect(game.cards, before);
  });

  test('Classic Rummy lays down a run and then extends it', () async {
    final game = await _rummy('classic', _openDeal());
    addTearDown(game.dispose);
    await game.action(1, 'take');
    await game.tap(3, 2);
    await game.action(1, 'discard');
    expect(game.cards['hand'], hasLength(11));
    await game.action(1, 'clear');
    for (final i in [0, 1, 2]) {
      await game.tap(i, 1);
    }
    await game.action(1, 'meld');
    expect(game.cards['groups'], [_gin.take(3).toList()]);
    await game.tap(0, 1);
    await game.action(1, 'add_1');
    expect(game.cards['groups'], [_gin.take(4).toList()]);
    expect(game.cards['hand'], hasLength(7));
    await game.tap(0, 1);
    await game.action(1, 'discard');
    expect(game.cards['drawn'], isFalse);
    expect(game.cards['hand'], hasLength(6));
    // The computer takes the five of hearts to complete a second run.
    expect(game.cards['bot'], ['diamond-2']);
  });

  test('Rommé 40 commits the opening melds together at 40 points', () async {
    final game = await _rummy('romme', _openDeal(german: true));
    addTearDown(game.dispose);
    await game.action(1, 'take');
    // Neither duplicate suits nor two jokers are allowed in a set.
    for (final indices in [
      [3, 4, 8],
      [3, 5, 9],
    ]) {
      for (final i in indices) {
        await game.tap(i % 7, 1 + i ~/ 7);
      }
      await game.action(1, 'meld');
      expect(game.cards['staged'], isEmpty);
      await game.action(1, 'clear');
    }
    for (final i in [0, 1, 2]) {
      await game.tap(i, 1);
    }
    await game.action(1, 'meld');
    expect(game.note, contains('30 / 40'));
    expect(game.cards['groups'], isEmpty);
    final restored = await cardGame('rummy', saved: game.stored);
    addTearDown(restored.dispose);
    expect(restored.cards, game.cards);
    for (final i in [3, 4, 5]) {
      await restored.tap(i, 1);
    }
    await restored.action(1, 'meld');
    expect(restored.cards['opened'], isTrue);
    expect(restored.cards['groups'], hasLength(2));
    expect(restored.cards['hand'], hasLength(8));
    for (var i = 0; i < 2; i++) {
      await restored.tap(0, 1);
      await restored.action(1, 'add_1');
    }
    expect((restored.cards['groups'] as List).first, [
      'heart-10',
      'heart-jack',
      'heart-queen',
      'heart-king',
      'heart-ace',
    ]);
  });

  test('Gin requires distinct melds and allows no defensive layoffs', () async {
    final game = await _rummy('gin', _deal(_gin, _defender));
    addTearDown(game.dispose);
    await game.tap(0, 0);
    expect(game.cards['hand'], hasLength(10));
    await game.tap(2, 0);
    expect(game.cards['hand'], hasLength(11));
    // The upcard cannot immediately go back to the discard.
    await game.tap(3, 2);
    await game.action(1, 'discard');
    expect(game.cards['selected'], isNull);
    expect(game.cards['discard'], isEmpty);
    // Use the three of hearts in a run and the other threes as a set.
    await game.tap(4, 1);
    expect(game.note, contains('0 deadwood'));
    final restored = await cardGame('rummy', saved: game.stored);
    addTearDown(restored.dispose);
    expect(restored.cards, game.cards);
    await restored.action(1, 'knock');
    // 10♣ would extend the run, but gin protects it.
    expect(restored.note, contains('Gin · You win 37 points'));
    expect(restored.cards['hand'], hasLength(10));
    expect(restored.cards['discard'], ['heart-5']);
  });

  test('Defender completes sets and extends runs before an undercut', () async {
    final game = await _rummy(
      'gin',
      _deal(_knock, const [
        'heart-ace',
        'heart-2',
        'heart-queen',
        'spade-7',
        'spade-8',
        'spade-9',
        'club-2',
        'diamond-2',
        'spade-2',
        'club-6',
      ]),
    );
    addTearDown(game.dispose);
    await game.action(1, 'take');
    await game.tap(2, 2);
    expect(game.note, contains('6 deadwood'));
    await game.action(1, 'knock');
    expect(game.note, contains('Undercut · Computer wins 31 points'));
    expect(game.note, contains('You 6 · Computer 0'));
  });

  test('Ordinary knock scores only the difference', () async {
    final game = await _rummy(
      'gin',
      _deal(_knock, const [
        'heart-8',
        'diamond-3',
        'diamond-4',
        'diamond-5',
        'spade-4',
        'spade-5',
        'spade-6',
        'diamond-king',
        'club-king',
        'spade-king',
      ]),
    );
    addTearDown(game.dispose);
    await game.action(1, 'take');
    await game.tap(2, 2);
    await game.action(1, 'knock');
    expect(game.note, contains('Knock · You win 2 points'));
  });

  test('Computer may take the offered upcard and go gin', () async {
    final game = await _rummy('gin', _deal(_defender, _gin));
    addTearDown(game.dispose);
    await game.action(1, 'pass');
    expect(game.cards['stock'], hasLength(31));
    expect(game.cards['knocker'], 'bot');
    expect(game.note, contains('Gin · Computer wins 37 points'));
  });

  test(
    'Regular discard with two cards in stock ends the deal unscored',
    () async {
      final game = await _rummy('gin', _deal(_defender, _gin, stock: 3));
      addTearDown(game.dispose);
      await game.action(1, 'draw');
      await game.tap(3, 2);
      await game.action(1, 'knock');
      expect(game.cards['hand'], hasLength(11));
      await game.action(1, 'discard');
      expect(game.cards['stock'], hasLength(2));
      expect(game.note, contains('No score'));
      expect(game.toolbars[1]!.actions.map((a) => a.id), [
        'rules',
        'players',
        'new_deal',
      ]);
    },
  );
}
