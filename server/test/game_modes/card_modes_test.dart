import 'dart:io';

import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';

const modes = [
  'aces_up',
  'bridge',
  'canasta',
  'crazy_eights',
  'cribbage',
  'doppelkopf',
  'durak',
  'elevens',
  'euchre',
  'fifteen',
  'freecell',
  'go_fish',
  'golf',
  'hearts',
  'higher_lower',
  'klondike',
  'old_maid',
  'pairs',
  'poker',
  'poker_squares',
  'pyramid',
  'rummy',
  'schafkopf',
  'schnapsen',
  'schwimmen',
  'sevens',
  'skat',
  'spades',
  'spider',
  'war',
  'whist',
];

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'private tables orient trump and side hands relative to the viewer',
    () async {
      for (final (id, x, y, turns) in [
        ('durak', 7, 0, 1),
        ('schnapsen', 4, 1, 1),
        ('schwimmen', 0, 1, 1),
        ('schwimmen', 4, 3, 3),
      ]) {
        final game = await cardGame(id, ids: [1, 2]);
        addTearDown(game.dispose);
        final cell = VectorDefinition(x, y);
        for (final player in game.players) {
          expect(
            game.tableFor(player).getCell(cell).quarterTurns,
            turns,
            reason: id,
          );
        }
        final shared = game.sharedState.table.getCell(cell);
        expect(shared.quarterTurns, 0);
        expect(shared.objects.single.variation, isNull);
      }
    },
  );

  for (final id in modes) {
    test('$id deals, protects its board, reloads and closes', () async {
      final game = await cardGame(id, queued: true);
      addTearDown(game.dispose);
      game.flush();
      final original = game.round;
      final table = game.state.table;
      expect(table.isRestricted, isTrue);
      expect(table.cells, isNotEmpty);
      expect(table.cells.keys.every(table.containsCell), isTrue);
      expect(game.note, contains('## Rules'));
      expect(game.toolbars[1]!.editable, isFalse);
      expect(game.toolbars[1]!.boardHints!.moves, isNotNull);
      final stacks = game.toolbars[1]!.boardHints!.stacks;
      if (const {
        'aces_up',
        'golf',
        'klondike',
        'pyramid',
        'spider',
        'freecell',
      }.contains(id)) {
        expect(stacks, isNotNull);
        expect(stacks!.firstRow, greaterThanOrEqualTo(table.minCell!.y));
        expect(stacks.lastRow, lessThanOrEqualTo(table.maxCell!.y));
        if (id == 'pyramid') {
          expect(stacks.spacing, const CellSpacing(x: 0.5, y: 0.46));
        } else {
          expect(stacks.spacing, isNull);
        }
        expect(
          game.toolbars[1]!.actions.map((a) => a.id),
          isNot(contains('earlier')),
        );
        expect(
          game.toolbars[1]!.actions.map((a) => a.id),
          isNot(contains('later')),
        );
      } else {
        expect(stacks, isNull);
      }
      for (final cell in table.cells.values) {
        expect(cell.objects, hasLength(1));
        final card = cell.objects.single;
        expect(card.asset.toString(), 'core:cards');
        expect(card.variation == null, card.hidden);
      }
      expect(
        await game.event(NoteRemoved(original['game'] as String), 1),
        isTrue,
      );
      expect(
        await game.event(CellHideChanged(GlobalVectorDefinition('', 0, 0)), 1),
        isTrue,
      );
      expect(
        await game.event(CellRotated(GlobalVectorDefinition('', 0, 0)), 1),
        isTrue,
      );
      await game.action(1, 'unknown');
      await game.tap(-1, 1);
      await game.move(0, 0, 99, 99);
      expect(game.round, original);
      await game.plugin.collectState();
      final restored = await cardGame(id, saved: game.stored);
      addTearDown(restored.dispose);
      expect(game.round['elapsedMs'], greaterThanOrEqualTo(0));
      expect(game.round, {...original, 'elapsedMs': game.round['elapsedMs']});
      expect(restored.round, game.round);
      expect(restored.state.table.cells, table.cells);
      if (original['variant'] != null) {
        await restored.action(1, 'rules');
        final options = restored.state.dialogs.single.actions!;
        expect(options.length, greaterThan(1));
        expect(options.first.id, original['variant']);
        for (final option in options.skip(1)) {
          final dialog = restored.state.dialogs.single;
          await restored.event(
            DialogCloseRequest(
              dialog.id,
              GameDialogValue(const {}, option.id!),
            ),
            1,
          );
          expect(restored.round['variant'], option.id);
          expect(restored.state.dialogs, isEmpty);
          expect(restored.state.table.cells, isNotEmpty);
          final reopened = await cardGame(id, saved: restored.stored);
          addTearDown(reopened.dispose);
          expect(reopened.round, restored.round);
          expect(reopened.state.table.cells, restored.state.table.cells);
          if (option != options.last) await restored.action(1, 'rules');
        }
      }
      await game.action(1, 'new_deal');
      expect(game.cards, isNot(original['state']));
      await game.plugin.close();
      game.flush();
      expect(game.state.table.isRestricted, isFalse);
      expect(game.toolbars[0]!.editable, isTrue);
    });
  }

  test('core pack lists player counts separately from the objective', () {
    final pack = SetonixData.fromData(
      File('packs/core.stnx').readAsBytesSync(),
      'core',
    );
    final labels = pack.getTranslationsStore();
    expect(pack.getModes(), unorderedEquals([...modes, 'blackjack', 'chess']));
    expect(pack.getScripts(), isNot(contains('')));
    for (final id in [...modes, 'blackjack', 'chess']) {
      final mode = pack.getMode(id)!;
      expect(pack.getAsset(mode.preview!), isNotEmpty);
      final objective = labels.getModeTranslation(id).description;
      expect(objective, isNotEmpty);
      expect(
        objective,
        isNot(
          matches(
            RegExp(r'\bplayers?\b|^solo\b|\bCPU\b', caseSensitive: false),
          ),
        ),
      );
      final players = mode.players!;
      expect(players.min, id == 'chess' ? 2 : 1);
      expect(players.max, switch (id) {
        'pairs' || 'higher_lower' => null,
        'blackjack' => 26,
        'aces_up' ||
        'elevens' ||
        'freecell' ||
        'golf' ||
        'klondike' ||
        'poker_squares' ||
        'pyramid' ||
        'spider' => 1,
        'poker' || 'skat' => 3,
        'bridge' ||
        'doppelkopf' ||
        'euchre' ||
        'hearts' ||
        'old_maid' ||
        'schafkopf' ||
        'schwimmen' ||
        'sevens' ||
        'spades' ||
        'whist' => 4,
        _ => 2,
      });
      expect(
        pack.getScriptSource(mode.script!, libraries: mode.libraries),
        isNotEmpty,
      );
    }
  });

  test(
    'only the active player can change rules and the choice persists',
    () async {
      final game = await cardGame('golf', ids: [1, 2]);
      addTearDown(game.dispose);
      await game.action(1, 'draw');
      final start = game.round;
      expect(start['variant'], 'classic');
      Future<void> choose(int id, GameDialog dialog, String button) async {
        await game.event(
          DialogCloseRequest(dialog.id, GameDialogValue(const {}, button)),
          id,
        );
      }

      await game.action(2, 'rules');
      expect(game.state.dialogs, isEmpty);
      await game.action(1, 'rules');
      final first = game.state.dialogs.single;
      expect(first.actions!.map((a) => a.id), ['classic', 'wrap']);
      await choose(2, first, 'wrap');
      expect(game.state.dialogs.single, first);
      await choose(1, first, '');
      expect(game.state.dialogs, isEmpty);
      expect(game.round, start);
      await game.action(1, 'rules');
      await choose(1, first, 'wrap');
      expect(game.round, start);
      await choose(1, game.state.dialogs.single, 'classic');
      expect(game.round, start);
      await game.action(1, 'rules');
      await choose(1, game.state.dialogs.single, 'wrap');
      expect(game.round['variant'], 'wrap');
      expect(game.note, contains('Kings and aces also connect'));
      expect(game.cards['stock'], hasLength(16));
      await game.action(1, 'undo');
      expect(game.cards['stock'], hasLength(16));
      await game.action(1, 'new_deal');
      expect(game.round['variant'], 'wrap');
      await game.tap(0, 5);
      final restored = await cardGame('golf', saved: game.stored);
      addTearDown(restored.dispose);
      expect(restored.round, game.round);
      await game.action(1, 'rules');
      await game.leave(1);
      await game.action(2, 'draw');
      expect(game.cards['stock'], hasLength(14));
    },
  );

  test('Golf allows king on ace only with wrap rules', () async {
    final classic = await cardGame(
      'golf',
      state: {
        'columns': [
          ['heart-king'],
          for (var i = 0; i < 6; i++) [],
        ],
        'stock': [],
        'waste': 'spade-ace',
      },
    );
    addTearDown(classic.dispose);
    expect(classic.round['variant'], 'classic');
    expect(classic.note, contains('Your score is 1'));
    final wrapped = await cardGame(
      'golf',
      saved: {
        'cards': {...classic.round, 'variant': 'wrap'},
      },
    );
    addTearDown(wrapped.dispose);
    await wrapped.tap(0, 0);
    expect(wrapped.note, contains('cleared all seven'));
  });

  test('a waiting login cannot take a turn or receive the controls', () async {
    final game = await cardGame('higher_lower', ids: []);
    addTearDown(game.dispose);
    game.players.add(2);
    Future<void> presence(String event, String reply) async {
      await game.plugin.plugin.runEvent(
        eventType: event,
        event: '{"type":"$event","channel":2}',
        serverEvent: '{"type":"$reply"}',
        source: 2,
        target: 2,
        cancelled: false,
      );
    }

    await presence('UserJoined', 'AuthenticatedRequested');
    expect(game.toolbars[2], isNull);
    await game.join(3);
    await game.action(3, 'higher');
    expect(game.round['turn'], 3);
    await presence('AuthenticateRequest', 'WorldInitialized');
    await game.action(3, 'lower');
    expect(game.round['turn'], 2);
    expect(game.toolbars[2]!.actions, isNotEmpty);
    // An app host can also lose all peers without a separate leave callback.
    game.players.remove(2);
    await game.action(3, 'higher');
    expect(game.cards['stock'], hasLength(48));
  });

  test(
    'Pairs reveals only chosen cards and awards a replay for a match',
    () async {
      final game = await cardGame('pairs', ids: [1, 2]);
      addTearDown(game.dispose);
      final cards = game.cards['cards'] as List;
      expect(cards.toSet(), hasLength(12));
      expect(
        game.state.table.cells.values.every(
          (cell) => cell.objects.single.hidden,
        ),
        isTrue,
      );
      final other = cards.indexWhere((card) => card != cards.first);
      final match = cards.lastIndexOf(cards.first);
      final start = game.round;
      await game.tap(0, 0, player: 2);
      await game.action(2, 'new_deal');
      expect(game.round, start);
      expect(await game.tap(0, 0), isTrue);
      await game.tap(0, 0);
      expect(game.cards['second'], isNull);
      expect(
        game.state.table
            .getCell(VectorDefinition.zero)
            .objects
            .single
            .variation,
        cards.first,
      );
      await game.tap(other % 6, other ~/ 6);
      await game.action(1, 'resolve');
      expect(game.round['turn'], 2);
      expect(game.cards['flips'], 1);
      expect(game.toolbars[1]!.actions, isEmpty);
      await game.tap(0, 0, player: 2);
      final resumed = await cardGame('pairs', saved: game.stored, ids: [1, 2]);
      addTearDown(resumed.dispose);
      await resumed.tap(match % 6, match ~/ 6, player: 2);
      await resumed.tap(0, 0, player: 2);
      expect(resumed.round['turn'], 2);
      expect(resumed.round['scores'], {'2': 1});
      expect(resumed.state.table.cells, hasLength(22));
      await resumed.leave(2);
      expect(resumed.round['turn'], 1);
      await resumed.join(2);
      expect(resumed.round['scores'], isEmpty);
      await resumed.tap(other % 6, other ~/ 6);
      expect(resumed.cards['first'], other + 1);
    },
  );

  test('Pairs ends after collecting the last two cards', () async {
    final game = await cardGame(
      'pairs',
      state: {
        'cards': ['heart-2', 'heart-2', ...List.filled(22, false)],
        'flips': 11,
      },
    );
    addTearDown(game.dispose);
    await game.tap(1, 0);
    await game.tap(0, 0);
    await game.action(1, 'resolve');
    expect(game.note, contains('All pairs found in 12 attempts'));
    expect(game.state.table.cells, isEmpty);
    expect(game.toolbars[1]!.actions.single.id, 'new_deal');
  });

  test(
    'Higher or Lower uses ace high, handles equal ranks and limits turns',
    () async {
      final game = await cardGame(
        'higher_lower',
        ids: [1, 2],
        state: {
          'last': 'heart-2',
          'current': 'heart-king',
          'higher': true,
          'stock': ['club-2', 'heart-ace', 'spade-ace'],
          'correct': 0,
          'streak': 0,
          'best': 0,
        },
      );
      addTearDown(game.dispose);
      await game.action(1, 'higher');
      await game.action(1, 'lower');
      expect(game.cards['current'], 'spade-ace');
      expect(game.round['turn'], 2);
      await game.action(2, 'lower');
      expect(game.note, contains('Equal'));
      expect(game.cards['streak'], 1);
      await game.action(1, 'lower');
      expect(game.cards['correct'], 2);
      expect(game.note, contains('Winner · 1'));
      final end = game.round;
      await game.action(2, 'higher');
      expect(game.round, end);
      await game.leave(1);
      await game.join(3);
      expect(game.note, contains('Winner · 1'));
    },
  );

  test('Fifteen blocks a threatened triple and recognizes a win', () async {
    final game = await cardGame(
      'fifteen',
      state: {
        'pool': [
          false,
          false,
          'heart-3',
          'heart-4',
          'heart-5',
          'heart-6',
          'heart-7',
          'heart-8',
          'heart-9',
        ],
        'hand': ['heart-ace'],
        'bot': ['heart-2'],
      },
    );
    addTearDown(game.dispose);
    await game.tap(3, 3); // 1 + 9 threatens 5.
    expect(game.cards['bot'], ['heart-2', 'heart-5']);
    await game.tap(1, 1); // Empty
    expect(game.cards['hand'], hasLength(2));
    await game.tap(3, 1); // 3
    expect(game.note, contains('computer made 15'));
    final finished = game.round;
    await game.tap(1, 2);
    expect(game.round, finished);
  });

  test(
    'Poker Squares scores rows and columns, including high and low aces',
    () async {
      final game = await cardGame(
        'poker_squares',
        state: {
          'grid': [
            'heart-10',
            'heart-jack',
            'heart-queen',
            'heart-king',
            'heart-ace',
            'club-ace',
            'club-2',
            'club-3',
            'club-4',
            'club-5',
            'diamond-2',
            'spade-2',
            'heart-2',
            'spade-3',
            'heart-3',
            'spade-6',
            'club-6',
            'heart-6',
            'diamond-6',
            'spade-4',
            'spade-7',
            'club-7',
            'spade-8',
            'club-8',
            false,
          ],
          'stock': ['diamond-10'],
        },
      );
      addTearDown(game.dispose);
      await game.tap(0, 0);
      expect(game.cards['stock'], hasLength(1));
      await game.move(5, 2, 4, 4);
      expect(game.note, contains('Rows · 100 / 75 / 25 / 50 / 5'));
      expect(game.note, contains('Columns · 0 / 2 / 0 / 0 / 0'));
      expect(game.note, contains('257 points'));
      await game.action(1, 'undo');
      expect(game.cards['stock'], ['diamond-10']);
      await game.tap(4, 4);
      expect(game.note, contains('257 points'));
    },
  );

  test('a malformed save is replaced by a playable state', () async {
    final game = await cardGame(
      'fifteen',
      state: {
        'pool': [true],
      },
    );
    addTearDown(game.dispose);
    expect(game.cards['pool'], hasLength(9));
    await game.tap(1, 1);
    expect(game.cards['hand'], hasLength(1));
    expect(game.cards['bot'], hasLength(1));
  });
}
