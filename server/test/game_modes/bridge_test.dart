import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

Map<String, dynamic> _opening() => {
  'hands': [
    for (final suit in ['club', 'diamond', 'heart', 'spade'])
      [
        for (var n = 2; n <= 10; n++) '$suit-$n',
        '$suit-jack',
        '$suit-queen',
        '$suit-king',
        '$suit-ace',
      ],
  ],
  'trick': [],
  'lead': 1,
  'won': 0,
};

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('Bridge offers suit and level controls and can pass out', () async {
    final game = await cardGame(
      'bridge',
      state: {..._opening(), 'calls': [], 'offer': 1},
    );
    addTearDown(game.dispose);
    await game.tap(3, 3);
    await game.action(1, 'raise');
    expect(game.cards['offer'], 8); // Two hearts
    await game.action(1, 'nt');
    expect(game.cards['offer'], 10);
    await game.action(1, 'double');
    expect(game.cards['calls'], isEmpty);
    await game.action(1, 'pass');
    expect(game.cards['calls'], [0, 0, 0, 0]);
    expect(game.note, contains('Passed out'));
    expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
  });

  test('Dummy remains hidden until South leads against East', () async {
    final game = await cardGame(
      'bridge',
      state: {
        ..._opening(),
        'calls': [0, 0, 0, 5, 0, 0, 0],
      },
    );
    addTearDown(game.dispose);
    final table = game.state.table;
    expect(table.getCell(VectorDefinition.zero).objects, isEmpty);
    expect(game.note, contains('East · 1NT'));
    await game.tap(0, 5);
    final top = game.state.table.getCell(VectorDefinition.zero).objects;
    expect(top.single.variation, startsWith('diamond-'));
    expect(game.cards['won'], 0);
    expect(game.note, contains('South wins trick 1'));
  });

  test('Redouble and play both hands when North declares', () async {
    final game = await cardGame(
      'bridge',
      state: {
        ..._opening(),
        'calls': [0, 0, 3, -1],
        'offer': 4,
      },
    );
    addTearDown(game.dispose);
    await game.action(1, 'double');
    expect(game.cards['calls'], [0, 0, 3, -1, -2, 0, 0, 0]);
    expect(game.note, contains('North · 1♥XX'));
    expect(game.cards['lead'], 4);
    await game.tap(0, 5);
    final restored = await cardGame('bridge', saved: game.stored);
    addTearDown(restored.dispose);
    expect(restored.note, contains('Play North'));
    await restored.tap(0, 5);
    expect(restored.cards, game.cards);
    await restored.move(0, 0, 3, 2);
    expect(restored.cards['won'], 1);
    expect(restored.note, contains('North wins trick 1'));
  });

  test('Non-vulnerable games, slams, doubles and penalties', () async {
    for (final (calls, trump, won, result) in [
      ([15, 0, 0, 0], null, 8, 'You & North score 400'),
      ([28, 0, 0, 0], 'heart', 12, 'You & North score 1010'),
      ([35, 0, 0, 0], null, 12, 'You & North score 1520'),
      ([8, -1, 0, 0, 0], 'heart', 8, 'You & North score 570'),
      ([21, -1, 0, 0, -2, 0, 0, 0], 'club', 6, 'West & East score 1600'),
    ]) {
      final game = await cardGame(
        'bridge',
        state: {
          'calls': calls,
          'hands': [
            ['club-ace'],
            ['club-2'],
            ['club-5'],
            ['club-9'],
          ],
          'lead': 1,
          'trick': [],
          'won': won,
          'trump': ?trump,
        },
      );
      addTearDown(game.dispose);
      await game.tap(0, 5);
      await game.tap(0, 0);
      expect(game.note, contains(result), reason: 'auction $calls');
      expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
    }
  });

  test(
    'Minibridge shows the dummy before choosing part score or game',
    () async {
      final state = _opening();
      final hands = state['hands'] as List;
      hands[0][0] = 'diamond-ace';
      hands[1][12] = 'club-2';
      final game = await cardGame(
        'bridge',
        saved: {
          'cards': {
            'game': 'Bridge',
            'humans': 1,
            'version': 1,
            'variant': 'mini',
            'scores': {},
            'state': {
              ...state,
              'points': [14, 6, 10, 10],
              'offer': 1,
            },
          },
        },
      );
      addTearDown(game.dispose);
      expect(
        game.state.table
            .getCell(VectorDefinition.zero)
            .objects
            .single
            .variation,
        'heart-2',
      );
      await game.action(1, 'nt');
      await game.action(1, 'game');
      expect(game.cards['miniBid'], 15);
      expect(game.note, contains('South · 3NT'));
      expect(game.note, contains('Play North'));
    },
  );
}
