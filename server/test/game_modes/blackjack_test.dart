import 'dart:convert';

import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/core_mode.dart';

final script = coreScript('blackjack');

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('native scripting preserves empty arrays and missing values', () async {
    final game = await _Game.load(
      code: r'''
      local board = Setonix.tables.current()
      local minimum, maximum = board:bounds()
      assert(minimum == nil and maximum == nil)
      assert(Setonix.storage.get("missing", 42) == 42)
      Setonix.storage.set("empty", Setonix.collections.copy({}))
      board:cell(0, 0):setObjects({})
    ''',
    );
    addTearDown(game.dispose);
    expect((jsonDecode(game.storage) as Map)['empty'], isA<List>());
  });

  test('publishes live notes without leaking the dealer hole card', () async {
    final game = await _Game.load(
      saved: _round(
        rules: 'dealer',
        hands: [
          ['heart-10', 'club-7'],
          ['diamond-10', 'club-6'],
        ],
        dealer: ['heart-6', 'club-5'],
        deck: ['spade-6', 'spade-10'],
      ),
    );
    addTearDown(game.dispose);
    var note = game.state.data.getNote('Blackjack')!;
    expect(note, contains('Player 1'));
    expect(note, isNot(contains('action:')));
    final toolbar = game.toolbars[1]!;
    expect(toolbar.editable, isFalse);
    expect(game.actions(1), ['Hit', 'Stand']);
    expect(game.actions(2), isEmpty);
    expect(note, contains('**Dealer:** 6 + hidden card'));
    expect(note, isNot(contains('**Dealer:** 11')));
    await game.action(1, 'stand');
    expect(game.state.data.getNote('Blackjack'), contains("Player 2's turn"));
    expect(game.actions(1), isEmpty);
    expect(game.actions(2), ['Hit', 'Stand']);
    await game.action(2, 'stand');
    note = game.state.data.getNote('Blackjack')!;
    expect(note, contains('Round complete'));
    expect(note, isNot(contains('action:')));
    expect(game.actions(1), ['Next round', 'Rules', 'Players']);
    expect(game.actions(2), ['Next round']);
    expect(note, contains('**Dealer:** 17'));
    final push = game.state.dialogs.first;
    expect(push.title, 'Push');
    expect(push.metrics['Dealer'], '17');
    expect(push.metrics['Points'], '17');
    expect(push.metrics['Moves'], '1');
    expect(game.state.dialogs.last.title, 'You lose');
    expect(note, isNot(contains('hidden card')));
    expect(await game.event(NoteChanged('Blackjack', 'changed'), 1), isTrue);
    expect(await game.event(NoteRemoved('Blackjack'), 1), isTrue);
  });

  test('deals two cards, enforces turns and leaves results visible', () async {
    final game = await _Game.load();
    addTearDown(game.dispose);
    expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
    await game.action(1, 'start');
    expect(game.round['phase'], 'playing');
    expect(game.seats.length, 2);
    expect(
      game.seats.every((seat) => (seat['hand'] as List).length == 2),
      isTrue,
    );
    expect(game.state.table.minCell, const VectorDefinition(0, 0));
    expect(game.state.table.maxCell, const VectorDefinition(5, 2));
    final before = jsonEncode(game.round);
    await game.action(2, 'hit');
    expect(jsonEncode(game.round), before);
    await game.action(1, 'stand');
    expect(game.round['turn'], 2);
    final hand = List.of(game.seats.first['hand'] as List);
    await game.action(1, 'hit');
    expect(game.seats.first['hand'], hand);
    await game.action(2, 'stand');
    expect(game.round['phase'], 'finished');
    expect(game.toolbars[2]!.boardHints!.moves, isEmpty);
    expect(game.seats.every((seat) => seat['result'] != null), isTrue);
    expect(
      game.state.table.getCell(const VectorDefinition(0, 1)).objects,
      hasLength(2),
    );
    expect(
      game.toolbars[1]!.actions
          .firstWhere((a) => a.id == 'blackjack_start')
          .enabled,
      isTrue,
    );
    final summary = game.state.dialogs.first;
    expect(summary.actions!.last.label, 'Next round');
    await game.choose(2, summary, 'blackjack_start');
    expect(game.round['number'], 1);
    await game.choose(1, summary, 'blackjack_start');
    expect(game.round['number'], 2);
    expect(game.state.dialogs, isEmpty);
    await game.choose(1, summary, 'blackjack_start');
    expect(game.round['number'], 2);
  });

  test(
    'scores several aces, includes the busting card and prevents replay',
    () async {
      final game = await _Game.load(
        saved: _round(
          hands: [
            ['heart-ace', 'diamond-ace'],
            ['heart-10', 'club-7'],
          ],
          deck: ['spade-9', 'club-king', 'heart-king', 'spade-3'],
        ),
      );
      addTearDown(game.dispose);
      await game.action(1, 'hit');
      expect(game.seats.first['hand'], hasLength(3));
      // A + A + 9 = 21, automatically advances.
      expect(game.seats.first['status'], 'stood');
      expect(game.round['turn'], 2);
      await game.action(2, 'hit');
      expect(game.round['phase'], 'finished');
      expect(game.seats.last['status'], 'bust');
      expect(
        game.state.table.getCell(const VectorDefinition(0, 2)).objects,
        hasLength(3),
      );
      final before = jsonEncode(game.round);
      await game.action(2, 'hit');
      expect(jsonEncode(game.round), before);
    },
  );

  test(
    'dealer reveals hole card, draws to 17 and pushes equal totals',
    () async {
      final game = await _Game.load(
        saved: _round(
          rules: 'dealer',
          hands: [
            ['heart-10', 'club-7'],
            ['diamond-10', 'diamond-9'],
          ],
          dealer: ['heart-6', 'club-5'],
          deck: ['spade-6', 'spade-10'],
        ),
      );
      addTearDown(game.dispose);
      expect(
        game.state.table
            .getCell(const VectorDefinition(1, 0))
            .objects[1]
            .hidden,
        isTrue,
      );
      await game.action(1, 'stand');
      await game.action(2, 'stand');
      expect(game.round['dealer'], ['heart-6', 'club-5', 'spade-6']);
      expect(game.seats.first['result'], 'push');
      expect(game.seats.last['result'], 'win');
      expect(
        game.state.table
            .getCell(const VectorDefinition(1, 0))
            .objects
            .every((card) => !card.hidden),
        isTrue,
      );
    },
  );

  test('dealer stands on soft 17', () async {
    final game = await _Game.load(
      saved: _round(
        rules: 'dealer',
        hands: [
          ['heart-10', 'club-7'],
          ['diamond-ace', 'diamond-king'],
        ],
        statuses: ['playing', 'blackjack'],
        dealer: ['heart-ace', 'club-6'],
        deck: ['spade-6', 'spade-10'],
      ),
    );
    addTearDown(game.dispose);
    await game.action(1, 'stand');
    expect(game.round['dealer'], ['heart-ace', 'club-6']);
    expect(game.seats.first['result'], 'push');
    expect(game.seats.last['result'], 'win');
  });

  test('natural blackjack beats a dealer 21 made with three cards', () async {
    final saved = _round(
      rules: 'dealer',
      hands: [
        ['diamond-ace', 'diamond-king'],
        ['heart-7', 'club-7', 'diamond-7'],
      ],
      statuses: ['blackjack', 'playing'],
      dealer: ['heart-10', 'club-6'],
      deck: ['spade-5', 'spade-10'],
    )..['turn'] = 2;
    final game = await _Game.load(saved: saved);
    addTearDown(game.dispose);
    await game.action(2, 'stand');
    expect(game.round['dealer'], ['heart-10', 'club-6', 'spade-5']);
    expect(game.seats.first['result'], 'win');
    expect(game.seats.last['result'], 'push');
  });

  test('dealer blackjack pushes naturals and beats other 21s', () async {
    final game = await _Game.load(
      saved: _round(
        rules: 'dealer',
        hands: [
          ['heart-7', 'club-7', 'diamond-7'],
          ['diamond-ace', 'diamond-king'],
        ],
        statuses: ['playing', 'blackjack'],
        dealer: ['heart-ace', 'club-king'],
        deck: ['spade-6'],
      ),
    );
    addTearDown(game.dispose);
    await game.action(1, 'stand');
    expect(game.seats.first['result'], 'loss');
    expect(game.seats.last['result'], 'push');
  });

  test(
    'rules dialog only accepts a choice from the host between rounds',
    () async {
      final game = await _Game.load();
      addTearDown(game.dispose);
      expect(game.actions(1), ['Deal', 'Rules', 'Players']);
      expect(game.actions(2), ['Deal']);
      await game.action(2, 'rules');
      expect(game.state.dialogs, isEmpty);
      await game.action(1, 'rules');
      final dialog = game.state.dialogs.single;
      expect(game.dialogTarget, 1);
      expect(dialog.title, 'Blackjack rules');
      expect(dialog.actions!.map((a) => a.label), ['Dealer', 'Competition']);
      await game.choose(2, dialog, 'dealer');
      expect(game.state.dialogs.single, dialog);
      expect(game.round['rules'], 'competitive');
      await game.choose(1, dialog, '');
      expect(game.state.dialogs, isEmpty);
      expect(game.round['rules'], 'competitive');
      await game.action(1, 'rules');
      final reopened = game.state.dialogs.single;
      await game.choose(1, dialog, 'dealer');
      expect(game.round['rules'], 'competitive');
      await game.choose(1, reopened, 'dealer');
      expect(game.state.dialogs, isEmpty);
      expect(game.round['rules'], 'dealer');
      expect(game.state.data.getNote('Blackjack'), contains('Beat the dealer'));
      await game.action(1, 'rules');
      await game.choose(1, game.state.dialogs.single, 'competitive');
      expect(game.round['rules'], 'competitive');
      await game.action(1, 'rules');
      final pending = game.state.dialogs.single;
      await game.action(2, 'start');
      expect(game.state.dialogs, isEmpty);
      await game.choose(1, pending, 'dealer');
      expect(game.round['rules'], 'competitive');
      await game.action(1, 'rules');
      expect(game.state.dialogs, isEmpty);
    },
  );

  test('only the host can select extra bots between rounds', () async {
    final game = await _Game.load();
    addTearDown(game.dispose);
    expect(game.round['bots'], 0);
    await game.action(2, 'players');
    expect(game.state.dialogs, isEmpty);
    await game.action(1, 'players');
    final menu = game.state.dialogs.single;
    expect(game.dialogTarget, 1);
    expect(menu.actions!.map((a) => a.label), [
      'No bots',
      '1 bot',
      '2 bots',
      '3 bots',
    ]);
    await game.choose(2, menu, '3');
    await game.action(1, 'rules');
    expect(game.state.dialogs.single, menu);
    await game.choose(1, menu, 'dealer');
    expect(game.round['bots'], 0);
    expect(game.round['rules'], 'competitive');
    await game.action(1, 'players');
    await game.choose(1, game.state.dialogs.single, '4');
    expect(game.round['bots'], 0);
    await game.action(1, 'players');
    await game.choose(1, menu, '1');
    expect(game.round['bots'], 0);
    await game.choose(1, game.state.dialogs.single, '2');
    expect(game.round['bots'], 2);
    await game.action(1, 'start');
    expect(game.seats.map((s) => s['id']), [1, 2, null, null]);
    expect(game.seats.map((s) => s['bot']), [null, null, 1, 2]);
    expect(game.round['deck'], hasLength(44));
    expect(game.state.table.maxCell, const VectorDefinition(5, 4));
    expect(game.toolbars.keys, unorderedEquals([1, 2]));
    await game.action(1, 'players');
    expect(game.state.dialogs, isEmpty);
    final restored = await _Game.load(saved: game.round);
    addTearDown(restored.dispose);
    expect(restored.round, game.round);
    await restored.action(1, 'stand');
    await restored.action(2, 'stand');
    expect(restored.round['phase'], 'finished');
    expect(
      restored.seats
          .skip(2)
          .every((s) => s['result'] != null && s['result'] != 'left'),
      isTrue,
    );
    expect(restored.state.data.getNote('Blackjack'), contains('Bot 2'));
    expect(restored.state.dialogs, hasLength(2));
    for (final (index, summary) in restored.state.dialogs.indexed) {
      await restored.choose(index + 1, summary, 'view');
    }
    expect(restored.state.dialogs, isEmpty);
    await restored.action(1, 'players');
    await restored.choose(1, restored.state.dialogs.single, '0');
    expect(restored.round['bots'], 0);
    expect(restored.seats, hasLength(4));
    await restored.action(2, 'start');
    expect(restored.seats, hasLength(2));
    expect(restored.state.table.maxCell, const VectorDefinition(5, 2));
  });

  test(
    'bots stand on soft 17, hit below 17 and settle before the dealer',
    () async {
      final saved = _round(
        rules: 'dealer',
        hands: [
          ['heart-9', 'heart-10'],
          ['diamond-ace', 'club-6'],
          ['club-10', 'heart-6'],
          ['club-9', 'club-5'],
        ],
        deck: ['spade-5', 'club-king', 'spade-2'],
        dealer: ['diamond-10', 'diamond-6'],
        statuses: ['playing', 'waiting', 'waiting', 'waiting'],
        bots: 3,
      );
      final game = await _Game.load(ids: [1], saved: saved);
      addTearDown(game.dispose);
      await game.action(1, 'stand');
      expect(game.round['phase'], 'finished');
      expect(game.seats[1]['hand'], ['diamond-ace', 'club-6']);
      expect(game.seats[2]['hand'], ['club-10', 'heart-6', 'spade-5']);
      expect(game.seats[3]['status'], 'bust');
      expect(game.round['dealer'], ['diamond-10', 'diamond-6', 'spade-2']);
      expect(game.seats.map((s) => s['result']), [
        'win',
        'loss',
        'win',
        'loss',
      ]);
      expect(game.sent.whereType<MessageSent>(), hasLength(1));
      expect(game.toolbars.keys, [1]);
    },
  );

  for (final (rules, limit) in [('competitive', 26), ('dealer', 25)]) {
    test(
      '$rules gives humans priority when bots would exhaust the deck',
      () async {
        final ids = List.generate(limit - 1, (i) => i + 1);
        final game = await _Game.load(ids: ids);
        addTearDown(game.dispose);
        await game.action(1, 'rules');
        await game.choose(1, game.state.dialogs.single, rules);
        await game.action(1, 'players');
        await game.choose(1, game.state.dialogs.single, '3');
        await game.action(1, 'start');
        expect(game.seats.take(ids.length).map((s) => s['id']), ids);
        expect(game.seats, hasLength(limit));
        expect(game.seats.last['bot'], 1);
        expect(
          game.seats.every((s) => (s['hand'] as List).length == 2),
          isTrue,
        );
        expect(game.round['deck'], isEmpty);
        for (final id in ids) {
          if (game.actions(id).contains('Stand')) {
            await game.action(id, 'stand');
          }
        }
        expect(game.round['phase'], 'finished');
        expect(game.seats.last['result'], isNot('left'));
        expect(game.round['bots'], 3);
      },
    );
  }

  test('messages stay in chat and never trigger game actions', () async {
    final game = await _Game.load();
    addTearDown(game.dispose);
    game.sent.clear();
    for (final text in [
      '/deal',
      '!deal',
      '/rules dealer',
      '/help',
      '!scores',
    ]) {
      expect(await game.event(MessageRequest(text), 1), isFalse);
    }
    expect(game.round['phase'], 'ready');
    expect(game.round['rules'], 'competitive');
    expect(game.sent, isEmpty);
    await game.action(1, 'start');
    final before = game.round;
    for (final text in ['/hit', '!stand', '/stay']) {
      expect(await game.event(MessageRequest(text), 1), isFalse);
    }
    expect(game.round, before);
  });

  test(
    'late join spectates and leaving the active seat advances the round',
    () async {
      final game = await _Game.load(
        saved: _round(
          hands: [
            ['heart-10', 'club-7'],
            ['diamond-10', 'diamond-9'],
          ],
          deck: ['spade-6'],
        ),
      );
      addTearDown(game.dispose);
      game.players.add(3);
      await game.event(
        UserJoined(channel: 3, info: const ConnectionInfoMapper().decode({})),
        3,
      );
      expect(game.seats, hasLength(2));
      expect(game.actions(3), isEmpty);
      game.players.remove(1);
      game.plugin.eventSystem.runLeaveCallback(
        1,
        const ConnectionInfoMapper().decode({}),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(game.seats.first['status'], 'left');
      expect(game.round['turn'], 2);
      await game.action(2, 'stand');
      expect(game.round['phase'], 'finished');
      await game.action(2, 'start');
      expect(game.seats.map((seat) => seat['id']), [2, 3]);
    },
  );

  test('reload retains deck order, hands, rules and current turn', () async {
    final game = await _Game.load(
      saved: _round(
        rules: 'dealer',
        hands: [
          ['heart-10', 'club-7'],
          ['diamond-10', 'diamond-9'],
        ],
        deck: ['spade-2', 'spade-3'],
        dealer: ['club-8', 'club-6'],
      ),
    );
    await game.action(1, 'stand');
    final saved = Map<String, dynamic>.from(game.round);
    game.dispose();
    final restored = await _Game.load(saved: saved);
    addTearDown(restored.dispose);
    expect(restored.round['turn'], 2);
    expect(restored.round['deck'], ['spade-2', 'spade-3']);
    expect(restored.round['rules'], 'dealer');
    await restored.action(2, 'hit');
    expect(restored.seats.last['hand'], ['diamond-10', 'diamond-9', 'spade-2']);
    expect(restored.round['phase'], 'finished');
  });

  test('empty deck stands instead of locking the turn', () async {
    final game = await _Game.load(
      saved: _round(
        hands: [
          ['heart-10', 'club-7'],
          ['diamond-10', 'diamond-9'],
        ],
        deck: [],
      ),
    );
    addTearDown(game.dispose);
    expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
    expect(game.actions(1), ['Stand']);
    await game.action(1, 'hit');
    expect(game.round['turn'], 2);
    await game.action(2, 'stand');
    expect(game.round['phase'], 'finished');
  });

  test(
    'queued board updates cannot reuse a card or lose the busting card',
    () async {
      final game = await _Game.load(
        queued: true,
        saved: _round(
          hands: [
            ['heart-10', 'club-5'],
            ['diamond-10', 'diamond-9'],
          ],
          deck: ['spade-2', 'spade-king', 'spade-3'],
        ),
      );
      addTearDown(game.dispose);
      await game.action(1, 'hit');
      await game.action(1, 'hit');
      expect(game.seats.first['hand'], [
        'heart-10',
        'club-5',
        'spade-2',
        'spade-king',
      ]);
      expect(game.seats.first['status'], 'bust');
      expect(game.round['deck'], ['spade-3']);
      game.flush();
      final hand = game.state.table
          .getCell(const VectorDefinition(0, 1))
          .objects;
      expect(hand.map((card) => card.variation), [
        'heart-10',
        'club-5',
        'spade-2',
        'spade-king',
      ]);
    },
  );

  test('dragging the deck uses the same turn rules as the toolbar', () async {
    final game = await _Game.load(
      ids: [1, 2, 3],
      saved: _round(
        hands: [
          ['heart-10', 'club-5'],
          ['diamond-10', 'diamond-9'],
        ],
        deck: ['spade-6', 'spade-3'],
      ),
    );
    addTearDown(game.dispose);
    const deck = VectorDefinition.zero;
    const first = VectorDefinition(0, 1);
    const second = VectorDefinition(0, 2);
    BoardHints hints(int id) => game.toolbars[id]!.boardHints!;
    expect(hints(1).canDrag(deck, 0), isTrue);
    expect(hints(1).canDrag(deck, 1), isFalse);
    expect(hints(1).canDrag(first, 0), isFalse);
    expect(hints(1).target(deck, 0, first), 'move');
    expect(hints(1).target(deck, 0, second), isNull);
    expect(hints(2).moves, isEmpty);
    expect(hints(3).moves, isEmpty);
    game.sent.clear();
    expect(await game.event(ObjectsMoved('', [0], deck, first), 2), isTrue);
    expect(game.round['deck'], ['spade-6', 'spade-3']);
    expect(game.sent.whereType<ToolbarUpdated>(), isEmpty);
    expect(await game.event(ObjectsMoved('', [0], deck, first), 1), isTrue);
    expect(game.seats.first['status'], 'stood');
    expect(game.round['turn'], 2);
    expect(game.seats.first['hand'], hasLength(3));
    expect(hints(1).moves, isEmpty);
    expect(hints(2).target(deck, 0, second), 'move');
    expect(hints(2).target(deck, 0, first), isNull);
    expect(game.sent.whereType<ToolbarUpdated>(), hasLength(2));
  });

  test(
    'blocks sandbox edits and restores table bounds when the mode closes',
    () async {
      final game = await _Game.load();
      addTearDown(game.dispose);
      expect(
        await game.event(
          TableBoundsChanged(
            '',
            minCell: const VectorDefinition(-9, -9),
            maxCell: const VectorDefinition(9, 9),
          ),
          1,
        ),
        isTrue,
      );
      expect(
        await game.event(CellHideChanged(GlobalVectorDefinition('', 0, 0)), 1),
        isTrue,
      );
      expect(
        await game.event(
          ShuffleCellRequest(GlobalVectorDefinition('', 0, 0)),
          1,
        ),
        isTrue,
      );
      await game.plugin.close();
      expect(game.state.table.isRestricted, isFalse);
      expect(game.toolbars[0]!.editable, isTrue);
    },
  );
}

Map<String, dynamic> _round({
  String rules = 'competitive',
  required List<List<String>> hands,
  required List<String> deck,
  List<String> dealer = const [],
  List<String> statuses = const ['playing', 'waiting'],
  int bots = 0,
}) => {
  'version': 2,
  if (bots > 0) 'bots': bots,
  'tableName': '',
  'rules': rules,
  'host': 1,
  'number': 1,
  'phase': 'playing',
  'turn': 1,
  'rows': hands.length,
  'deck': deck,
  'dealer': dealer,
  'players': [
    for (var i = 0; i < hands.length; i++)
      {
        if (i < hands.length - bots)
          'id': i + 1
        else
          'bot': i + 1 - (hands.length - bots),
        'hand': hands[i],
        'status': statuses[i],
      },
  ],
};

class _Game implements PluginServerInterface {
  @override
  WorldState state = WorldState(data: SetonixData.empty());
  @override
  final List<int> players;
  final bool queued;
  final pending = <PlayableWorldEvent>[];

  _Game({List<int>? ids, this.queued = false}) : players = ids ?? [1, 2];
  String storage = '{}';
  late RustSetonixPlugin plugin;
  final toolbars = <int, GameToolbar>{};
  final sent = <PlayableWorldEvent>[];
  int? dialogTarget;

  Map<String, dynamic> get round =>
      (jsonDecode(storage) as Map)['round'] as Map<String, dynamic>;
  List<Map<String, dynamic>> get seats =>
      (round['players'] as List).cast<Map<String, dynamic>>();

  static Future<_Game> load({
    Map<String, dynamic>? saved,
    String? code,
    List<int>? ids,
    bool queued = false,
  }) async {
    final game = _Game(ids: ids, queued: queued);
    if (saved != null) game.storage = jsonEncode({'round': saved});
    game.plugin = await RustSetonixPlugin.build(
      (callback) => LuauPlugin(
        code: code ?? 'math.randomseed(42)\n$script',
        callback: callback,
      ),
      game,
      location: ItemLocation('core', 'blackjack'),
    );
    return game;
  }

  Iterable<String> actions(int id) {
    final buttons = toolbars[id]!.actions;
    expect(buttons.every((a) => a.enabled && a.showInToolbar), isTrue);
    return buttons.map((a) => a.label);
  }

  Future<void> action(int id, String name) async {
    expect(await event(ToolbarActionRequest('blackjack_$name'), id), isTrue);
  }

  Future<void> choose(int id, GameDialog dialog, String button) async {
    await event(
      DialogCloseRequest(dialog.id, GameDialogValue(const {}, button)),
      id,
    );
  }

  Future<bool> event(WorldEvent input, int source) async {
    final event = Event(
      clientEvent: input,
      source: source,
      target: 0,
      serverEvent: null,
    );
    await plugin.eventSystem.fire(event);
    return event.cancelled;
  }

  @override
  Future<void> process(WorldEvent event, {bool force = false}) async =>
      throw StateError('Unexpected client request: $event');

  @override
  Future<void> sendEvent(PlayableWorldEvent event, {int target = 0}) async {
    sent.add(event);
    if (event is DialogOpened) dialogTarget = target;
    if (queued &&
        event is ServerWorldEvent &&
        event is! ToolbarUpdated &&
        event is! MessageSent) {
      pending.add(event);
      return;
    }
    apply(event, target);
  }

  void flush() {
    for (final event in pending) {
      apply(event, 0);
    }
    pending.clear();
  }

  void apply(PlayableWorldEvent event, int target) {
    if (event is ToolbarUpdated) {
      toolbars[target] = event.toolbar;
    } else if (event is ServerWorldEvent && event is! MessageSent) {
      final result = processServerEvent(event, state, signature: const []);
      if (result.state != null) state = result.state!;
    }
  }

  @override
  String getScriptState(String plugin) => storage;
  @override
  void setScriptState(String plugin, String state) => storage = state;
  void dispose() => plugin.dispose();
}
