import 'dart:convert';

import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/core_mode.dart';

import '../support/script_game.dart';

final script = coreScript('chess');
final rules = script.split('-- Mode integration.').first;
const fixtures = r'''
local function fen(text)
  local fields = string.split(text, " ")
  local position = {board = {}, turn = fields[2], rights = fields[3] == "-" and "" or fields[3], ep = fields[4] ~= "-" and fields[4] or nil, halfmove = tonumber(fields[5]) or 0, fullmove = tonumber(fields[6]) or 1}
  for y, rank in ipairs(string.split(fields[1], "/")) do
    local x = 1
    for index = 1, #rank do
      local char = string.sub(rank, index, index)
      if tonumber(char) then x += tonumber(char)
      else
        position.board[square(x, y)] = (char == string.upper(char) and "w" or "b") .. string.lower(char)
        x += 1
      end
    end
  end
  return position
end
local function perft(position, depth)
  if depth == 0 then return 1 end
  local count = 0
  for _, move in ipairs(Chess.moves(position)) do count += perft(Chess.apply(position, move), depth - 1) end
  return count
end
''';

Future<void> checkRules(String assertions) async {
  final game = await ScriptGame.load('$rules\n$fixtures\n$assertions');
  game.dispose();
}

extension on ScriptGame {
  Future<void> drag(int id, String move) async {
    VectorDefinition square(int offset) => VectorDefinition(
      'abcdefgh'.indexOf(move[offset]) + 1,
      9 - int.parse(move[offset + 1]),
    );
    expect(move, hasLength(4));
    expect(
      await event(ObjectsMoved('', [0], square(0), square(2)), id),
      isTrue,
    );
  }

  GameDialog get dialog => state.dialogs.single;

  Future<bool> answer(int id, String button, {String? dialogId}) => event(
    DialogCloseRequest(dialogId ?? dialog.id, GameDialogValue({}, button)),
    id,
  );

  Iterable<String> buttons(int id) => toolbars[id]!.actions.map((a) => a.id);
}

Map<String, dynamic> matchPosition(
  Map<String, String> board, {
  String turn = 'w',
  String rights = '',
  String? ep,
  int halfmove = 0,
}) => {
  'chess.match': <String, dynamic>{
    'version': 1,
    'position': {
      'board': board,
      'turn': turn,
      'rights': rights,
      'ep': ep,
      'halfmove': halfmove,
      'fullmove': 1,
    },
    'tableName': '',
    'phase': 'playing',
    'seats': {'w': 1, 'b': 2},
    'hotseat': false,
    'repetitions': <String, int>{},
    'history': <String>[],
    'votes': <String, bool>{},
  },
};

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'initial and castling-rich positions have known legal move counts',
    () async {
      await checkRules(r'''
      assert(perft(Chess.new(), 1) == 20)
      assert(perft(Chess.new(), 2) == 400)
      assert(perft(Chess.new(), 3) == 8902)
      local kiwi = fen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
      assert(perft(kiwi, 1) == 48)
      assert(perft(kiwi, 2) == 2039)
    ''');
    },
  );

  test(
    'pins, king adjacency and en passant discovered checks are illegal',
    () async {
      await checkRules(r'''
      local p = fen("k3r3/8/8/3pP3/8/8/8/4K3 w - d6 0 1")
      assert(not Chess.find(p, "e5", "d6"))
      assert(Chess.find(p, "e5", "e6"))
      assert(Chess.key(p) == Chess.key(fen("k3r3/8/8/3pP3/8/8/8/4K3 w - - 0 1")))
      p = fen("k7/8/8/3pP3/8/8/8/4K3 w - d6 0 1")
      local capture = Chess.find(p, "e5", "d6")
      assert(capture and capture.enPassant)
      local next = Chess.apply(p, capture)
      assert(next.board.d6 == "wp" and next.board.d5 == nil and next.board.e5 == nil)
      assert(Chess.key(p) ~= Chess.key(fen("k7/8/8/3pP3/8/8/8/4K3 w - - 0 1")))
      assert(not Chess.find(fen("8/8/8/8/8/4k3/8/4K3 w - - 0 1"), "e1", "e2"))
      assert(not Chess.find(fen("k3r3/8/8/8/8/8/4R3/4K3 w - - 0 1"), "e2", "d2"))
    ''');
    },
  );

  test(
    'castling moves the rook, checks transit and consumes historical rights',
    () async {
      await checkRules(r'''
      local p = fen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
      local next = Chess.apply(p, Chess.find(p, "e1", "g1"))
      assert(next.board.g1 == "wk" and next.board.f1 == "wr" and not next.board.h1)
      assert(next.rights == "kq")
      next = Chess.apply(p, Chess.find(p, "a1", "a8"))
      assert(next.rights == "Kk")
      p = fen("4kr2/8/8/8/8/8/8/R3K2R w KQ - 0 1")
      assert(not Chess.find(p, "e1", "g1") and Chess.find(p, "e1", "c1"))
      p = fen("r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1")
      next = Chess.apply(p, Chess.find(p, "e8", "c8"))
      assert(next.board.c8 == "bk" and next.board.d8 == "br" and next.rights == "KQ")
    ''');
    },
  );

  test(
    'all four promotions and insufficient-material cases are distinguished',
    () async {
      await checkRules(r'''
      local p = fen("4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
      for _, kind in ipairs({"q", "r", "b", "n"}) do
        local next = Chess.apply(p, Chess.find(p, "a7", "a8", kind))
        assert(next.board.a8 == "w" .. kind and next.halfmove == 0)
      end
      assert(Chess.insufficient(fen("4k3/8/8/8/8/8/8/4K3 w - - 0 1")))
      assert(Chess.insufficient(fen("4k3/8/8/8/8/8/8/2B1K3 w - - 0 1")))
      assert(not Chess.insufficient(fen("4k3/8/8/8/8/8/8/1NN1K3 w - - 0 1")))
      assert(not Chess.insufficient(fen("4k3/8/8/8/8/8/8/2BNK3 w - - 0 1")))
      assert(not Chess.valid({}))
      assert(not Chess.valid(fen("8/8/8/8/8/8/8/4K3 w - - 0 1")))
    ''');
    },
  );

  test(
    'dragging validates turn, ownership, piece indices and captures',
    () async {
      final game = await ScriptGame.load(script, ids: [1, 2, 3]);
      addTearDown(game.dispose);
      final before = jsonEncode(game.position);
      await game.drag(2, 'e2e4');
      await game.drag(3, 'e2e4');
      await game.event(
        ObjectsMoved(
          '',
          [0, 1],
          const VectorDefinition(5, 7),
          const VectorDefinition(5, 5),
        ),
        1,
      );
      await game.event(
        ObjectsMoved(
          'other',
          [0],
          const VectorDefinition(5, 7),
          const VectorDefinition(5, 5),
        ),
        1,
      );
      expect(jsonEncode(game.position), before);
      expect(
        await game.event(
          ObjectsMoved(
            '',
            [0],
            const VectorDefinition(5, 7),
            const VectorDefinition(5, 5),
          ),
          1,
        ),
        isTrue,
      );
      await game.drag(2, 'd7d5');
      await game.drag(1, 'e4d5');
      expect(game.board['d5'], 'wp');
      expect(game.board['e4'], isNull);
      expect(
        game.state.table.getCell(const VectorDefinition(4, 4)).objects,
        hasLength(1),
      );
      expect(
        game.state.table
            .getCell(const VectorDefinition(4, 4))
            .objects
            .single
            .asset
            .id,
        'chess_white',
      );
      expect(game.state.data.getNote('Chess'), contains('Black to move'));
      expect(game.toolbars[3]!.editable, isFalse);
    },
  );

  test('only the active player receives legal chess drag targets', () async {
    final game = await ScriptGame.load(script, ids: [1, 2, 3]);
    addTearDown(game.dispose);
    BoardHints hints(int id) => game.toolbars[id]!.boardHints!;
    const e2 = VectorDefinition(5, 7);
    const e4 = VectorDefinition(5, 5);
    const e7 = VectorDefinition(5, 2);
    const e5 = VectorDefinition(5, 4);
    expect(hints(1).canDrag(e2, 0), isTrue);
    expect(hints(1).canDrag(e2, 1), isFalse);
    expect(hints(1).canDrag(e7, 0), isFalse);
    expect(hints(1).target(e2, 0, e4), 'move');
    expect(hints(1).target(e2, 0, e5), isNull);
    expect(hints(2).moves, isEmpty);
    expect(hints(3).moves, isEmpty);
    expect(game.buttons(3), isEmpty);
    expect(game.buttons(1), ['chess_draw', 'chess_resign']);
    expect(game.toolbars[1]!.actions.every((a) => a.enabled), isTrue);
    game.sent.clear();
    await game.drag(1, 'e2e4');
    expect(hints(1).moves, isEmpty);
    expect(hints(2).target(e7, 0, e5), 'move');
    expect(game.sent.whereType<ToolbarUpdated>(), hasLength(2));
    await game.leave(3);
    game.toolbars.remove(3);
    await game.join(3);
    expect(hints(3).moves, isEmpty);
  });

  test('chat text does not play chess and the note is informational', () async {
    final game = await ScriptGame.load(script);
    addTearDown(game.dispose);
    final before = game.match;
    game.sent.clear();
    for (final text in ['/move e2e4', '!resign', '/chess', '!draw']) {
      expect(await game.command(1, text), isFalse);
    }
    expect(game.match, before);
    expect(game.sent, isEmpty);
    final note = game.state.data.getNote('Chess')!;
    expect(note, contains('White to move'));
    expect(note, isNot(contains('action:')));
    expect(note, isNot(contains('/move')));
  });

  test('en passant marks the empty destination as a capture', () async {
    final game = await ScriptGame.load(
      script,
      saved: matchPosition({
        'a8': 'bk',
        'e1': 'wk',
        'e5': 'wp',
        'd5': 'bp',
      }, ep: 'd6'),
    );
    addTearDown(game.dispose);
    final hints = game.toolbars[1]!.boardHints!;
    const e5 = VectorDefinition(5, 4);
    expect(hints.target(e5, 0, const VectorDefinition(4, 3)), 'capture');
    expect(hints.target(e5, 0, const VectorDefinition(5, 3)), 'move');
  });

  test('wrong-color drags and illegal moves explain the cause', () async {
    final game = await ScriptGame.load(script, ids: [1]);
    addTearDown(game.dispose);
    String reply() => game.sent.whereType<MessageSent>().last.message;
    final before = game.position;
    game.sent.clear();
    await game.event(
      ObjectsMoved(
        '',
        [0],
        const VectorDefinition(5, 2),
        const VectorDefinition(5, 4),
      ),
      1,
    );
    expect(reply(), "It is White's turn.");
    await game.drag(1, 'e3e4');
    expect(reply(), 'There is no piece on e3.');
    await game.drag(1, 'e2e5');
    expect(reply(), 'That pawn cannot move to e5.');
    await game.drag(1, 'a1a2');
    expect(reply(), 'You already have a piece on a2.');
    await game.drag(1, 'e2e2');
    expect(reply(), 'Choose a different square.');
    await game.action(1, 'chess_promote');
    expect(game.state.dialogs, isEmpty);
    expect(game.position, before);
    expect(game.sent, everyElement(isA<MessageSent>()));
    await game.drag(1, 'e2e4');
    await game.drag(1, 'e4e5');
    expect(reply(), "It is Black's turn.");
    expect(game.board['e4'], 'wp');
  });

  test(
    'a king cannot take the pawn on d7 defended by the queen on d1',
    () async {
      final game = await ScriptGame.load(script, ids: [1]);
      addTearDown(game.dispose);
      for (final move in 'd2d4 e7e5 d4e5 d7d6 e5d6 c7c6 e2e4 c6c5 d6d7'.split(
        ' ',
      )) {
        await game.drag(1, move);
      }
      expect(
        game.state.data.getNote('Chess'),
        contains('Black to move — check!'),
      );
      final hints = game.toolbars[1]!.boardHints!;
      const e8 = VectorDefinition(5, 1);
      const d7 = VectorDefinition(4, 2);
      expect(hints.markerAt(e8), 'check');
      expect(hints.target(e8, 0, d7), isNull);
      expect(hints.target(const VectorDefinition(4, 1), 0, d7), 'capture');
      await game.event(
        ObjectsMoved(
          '',
          [0],
          const VectorDefinition(5, 1),
          const VectorDefinition(4, 2),
        ),
        1,
      );
      expect(game.board['e8'], 'bk');
      expect(game.board['d7'], 'wp');
      expect(
        game.sent.whereType<MessageSent>().last.message,
        "White's queen on d1 attacks d7.",
      );
      await game.drag(1, 'd8d7');
      expect(game.board['d7'], 'bq');
      expect(game.position['turn'], 'w');
      expect(game.toolbars[1]!.boardHints!.markerAt(e8), isNull);
    },
  );

  test('moving a pinned piece warns about exposing the king', () async {
    final game = await ScriptGame.load(
      script,
      saved: matchPosition({'a8': 'bk', 'e8': 'br', 'e2': 'wr', 'e1': 'wk'}),
    );
    addTearDown(game.dispose);
    final before = game.position;
    await game.drag(1, 'e2d2');
    expect(
      game.sent.whereType<MessageSent>().last.message,
      'That move would leave your king in check.',
    );
    expect(game.position, before);
    await game.drag(1, 'e2e3');
    expect(game.board['e3'], 'wr');
  });

  test(
    'loading chess only repairs squares that differ from the match',
    () async {
      final game = await ScriptGame.load(script);
      addTearDown(game.dispose);
      expect(game.sent.whereType<ObjectsChanged>(), hasLength(32));
      await game.drag(1, 'e2e4');
      final restored = await ScriptGame.load(
        script,
        saved: game.stored,
        initial: game.state,
      );
      addTearDown(restored.dispose);
      expect(restored.sent.whereType<ObjectsChanged>(), isEmpty);

      final reset = await ScriptGame.load(script, initial: game.state);
      addTearDown(reset.dispose);
      expect(
        reset.sent.whereType<ObjectsChanged>().map((e) => e.cell.position),
        unorderedEquals([
          const VectorDefinition(5, 7),
          const VectorDefinition(5, 5),
        ]),
      );
    },
  );

  test('queued board updates never become the source of chess state', () async {
    final game = await ScriptGame.load(script, queued: true);
    addTearDown(game.dispose);
    await game.drag(1, 'e2e4');
    await game.drag(2, 'd7d5');
    await game.drag(1, 'e4d5');
    expect(game.board['d5'], 'wp');
    game.flush();
    expect(
      game.state.table
          .getCell(const VectorDefinition(4, 4))
          .objects
          .single
          .variation,
      'pawn',
    );
    expect(
      game.state.table.getCell(const VectorDefinition(5, 5)).objects,
      isEmpty,
    );
  });

  for (final (player, color, move, rank) in [
    (1, 'white', 'a7a8', 1),
    (2, 'black', 'a2a1', 8),
  ]) {
    test(
      'promotion choices show the $color pieces used on the board',
      () async {
        final turn = color[0];
        final game = await ScriptGame.load(
          script,
          saved: matchPosition({
            'e1': 'wk',
            'e8': 'bk',
            move.substring(0, 2): '${turn}p',
          }, turn: turn),
        );
        addTearDown(game.dispose);
        await game.drag(player, move);
        final choices = game.dialog.actions!;
        expect(choices.map((a) => a.id), ['q', 'r', 'b', 'n']);
        expect(choices.map((a) => a.label), [
          'Queen',
          'Rook',
          'Bishop',
          'Knight',
        ]);
        final asset = ItemLocation('core', 'chess_$color');
        for (final choice in choices) {
          expect(
            choice.figure,
            GameObject(asset, variation: choice.label.toLowerCase()),
          );
        }
        await game.answer(player, 'q');
        final cell = game.state.table.getCell(VectorDefinition(1, rank));
        expect(cell.objects.single, choices.first.figure);
      },
    );
  }

  test('promotion waits for the moving player and survives reload', () async {
    final game = await ScriptGame.load(
      script,
      saved: matchPosition({'e1': 'wk', 'e8': 'bk', 'a7': 'wp'}),
    );
    addTearDown(game.dispose);
    final hints = game.toolbars[1]!.boardHints!;
    const a7 = VectorDefinition(1, 2);
    expect(hints.target(a7, 0, const VectorDefinition(1, 1)), 'move');
    // All four promotion options point at the same single target.
    expect(hints.moves!.singleWhere((row) => row.first == 1), hasLength(6));
    await game.drag(1, 'a7a8');
    expect(game.match['pending'], isNotNull);
    expect(game.toolbars[1]!.boardHints!.moves, isEmpty);
    expect(game.board['a7'], 'wp');
    expect(game.buttons(1), ['chess_promote', 'chess_resign']);
    expect(game.buttons(2), ['chess_resign']);
    final first = game.dialog.id;
    await game.answer(2, 'q');
    expect(game.dialog.id, first);
    await game.answer(1, '');
    expect(game.state.dialogs, isEmpty);
    await game.action(1, 'chess_promote');
    expect(game.dialog.id, isNot(first));
    await game.answer(1, 'q', dialogId: first);
    await game.answer(1, 'k');
    expect(game.board['a7'], 'wp');
    final restored = await ScriptGame.load(script, saved: game.stored);
    addTearDown(restored.dispose);
    expect(restored.toolbars[1]!.boardHints!.moves, isEmpty);
    await restored.action(1, 'chess_promote');
    await restored.answer(1, 'n');
    expect(restored.board['a8'], 'wn');
    expect(restored.match['pending'], isNull);
    expect(restored.match['phase'], 'finished');
  });

  test('a replacement player can resume a pending promotion', () async {
    final game = await ScriptGame.load(
      script,
      saved: matchPosition({'e1': 'wk', 'e8': 'bk', 'a7': 'wp'}),
    );
    addTearDown(game.dispose);
    await game.drag(1, 'a7a8');
    final old = game.dialog.id;
    await game.leave(1);
    await game.join(3);
    expect(game.buttons(3), ['chess_white']);
    await game.action(3, 'chess_white');
    expect(game.buttons(3), contains('chess_promote'));
    await game.action(3, 'chess_promote');
    final current = game.sent.whereType<DialogOpened>().last.dialog;
    await game.answer(1, 'q', dialogId: old);
    expect(game.board['a7'], 'wp');
    await game.answer(3, 'r', dialogId: current.id);
    expect(game.board['a8'], 'wr');
  });

  test('checkmate blocks play and rematch needs both players', () async {
    final game = await ScriptGame.load(script, ids: [1, 2, 3]);
    addTearDown(game.dispose);
    for (final (id, move) in [
      (1, 'f2f3'),
      (2, 'e7e5'),
      (1, 'g2g4'),
      (2, 'd8h4'),
    ]) {
      await game.drag(id, move);
    }
    expect(game.match['result'], 'Black wins by checkmate.');
    expect(game.buttons(1), ['chess_rematch']);
    final results = game.state.dialogs;
    expect(results, hasLength(2));
    expect(results.first.title, 'Black wins by checkmate.');
    expect(results.last.title, contains('You win!'));
    expect(results.last.metrics['Moves'], '4');
    expect(results.last.metrics['Time'], isNotNull);
    expect(results.last.metrics, isNot(contains('Points')));
    expect(game.buttons(3), isEmpty);
    const e1 = VectorDefinition(5, 8);
    for (final toolbar in game.toolbars.values) {
      expect(toolbar.boardHints!.markerAt(e1), 'check');
      expect(toolbar.boardHints!.moves, isEmpty);
    }
    final before = jsonEncode(game.position);
    await game.drag(1, 'e2e4');
    await game.action(3, 'chess_rematch');
    await game.answer(1, 'chess_rematch', dialogId: results.last.id);
    expect(game.buttons(1), ['chess_rematch']);
    await game.answer(1, 'chess_rematch', dialogId: results.first.id);
    expect(game.buttons(1), isEmpty);
    expect(game.state.data.getNote('Chess'), contains('Waiting'));
    expect(jsonEncode(game.position), before);
    await game.answer(2, 'chess_rematch', dialogId: results.last.id);
    expect(game.state.dialogs, isEmpty);
    expect(game.match['phase'], 'playing');
    expect(game.board, hasLength(32));
    expect(game.position['rights'], 'KQkq');
    expect(game.toolbars[1]!.boardHints!.markerAt(e1), isNull);
    expect(game.toolbars[1]!.boardHints!.moves, isNotEmpty);
  });

  test('only the opponent can decide a pending draw offer', () async {
    final game = await ScriptGame.load(script, ids: [1, 2, 3]);
    addTearDown(game.dispose);
    await game.action(3, 'chess_draw');
    expect(game.state.dialogs, isEmpty);
    await game.action(2, 'chess_draw');
    final first = game.dialog.id;
    await game.answer(2, 'accept');
    await game.answer(3, 'accept');
    await game.action(2, 'chess_draw');
    expect(game.dialog.id, first);
    expect(game.buttons(2), ['chess_resign']);
    await game.answer(1, '');
    expect(game.state.dialogs, isEmpty);
    expect(game.match['offer'], 'b');
    await game.action(1, 'chess_draw');
    await game.answer(1, 'accept', dialogId: first);
    expect(game.match['phase'], 'playing');
    await game.answer(1, 'decline');
    expect(game.match['offer'], isNull);
    await game.action(2, 'chess_draw');
    final stale = game.dialog.id;
    await game.drag(1, 'e2e4');
    expect(game.state.dialogs, isEmpty);
    await game.answer(1, 'accept', dialogId: stale);
    expect(game.match['phase'], 'playing');
    expect(game.match['offer'], isNull);
  });

  test(
    'hot-seat results name the winning side and allow one rematch vote',
    () async {
      final game = await ScriptGame.load(script, ids: [1]);
      addTearDown(game.dispose);
      await game.action(1, 'chess_resign');
      await game.answer(1, 'resign');
      expect(game.dialog.title, 'Black wins by resignation.');
      await game.answer(1, 'chess_rematch');
      expect(game.state.dialogs, isEmpty);
      expect(game.match['phase'], 'playing');
      expect(game.match['elapsedMs'], 0);
    },
  );

  test('hot-seat decisions require a fresh confirmation', () async {
    final game = await ScriptGame.load(script, ids: [1]);
    addTearDown(game.dispose);
    await game.action(1, 'chess_resign');
    final first = game.dialog.id;
    await game.answer(1, '');
    await game.drag(1, 'e2e4');
    await game.action(1, 'chess_resign');
    expect(game.dialog.title, 'Resign as Black?');
    await game.answer(1, 'resign', dialogId: first);
    expect(game.match['phase'], 'playing');
    await game.answer(1, 'accept');
    expect(game.match['phase'], 'playing');
    await game.action(1, 'chess_draw');
    expect(game.match['phase'], 'playing');
    await game.answer(1, 'accept');
    expect(game.match['result'], 'Draw by agreement.');
    expect(game.dialog.title, 'Draw by agreement.');
    await game.answer(1, 'chess_rematch');
    expect(game.match['phase'], 'playing');
  });

  test('stalemate and seventy-five moves end automatically; fifty moves require a claim', () async {
    final stale = await ScriptGame.load(
      script,
      saved: matchPosition({'a8': 'bk', 'c6': 'wk', 'b6': 'wq'}, turn: 'b'),
    );
    addTearDown(stale.dispose);
    expect(stale.match['result'], 'Draw by stalemate.');
    final fifty = await ScriptGame.load(
      script,
      saved: matchPosition({'a8': 'bk', 'e1': 'wk', 'h1': 'wr'}, halfmove: 100),
    );
    addTearDown(fifty.dispose);
    expect(fifty.match['phase'], 'playing');
    await fifty.action(2, 'chess_claim');
    expect(fifty.state.dialogs, isEmpty);
    expect(fifty.match['phase'], 'playing');
    await fifty.action(1, 'chess_claim');
    expect(fifty.dialog.title, contains('fifty-move'));
    await fifty.answer(1, 'claim');
    expect(fifty.match['result'], contains('fifty-move'));
    final automatic = await ScriptGame.load(
      script,
      saved: matchPosition({'a8': 'bk', 'e1': 'wk', 'h1': 'wr'}, halfmove: 150),
    );
    addTearDown(automatic.dispose);
    expect(automatic.match['result'], contains('seventy-five'));
  });

  test('repetition can be claimed for an intended move and is automatic on five occurrences', () async {
    final game = await ScriptGame.load(script);
    addTearDown(game.dispose);
    Future<void> cycle() async {
      for (final (id, move) in [
        (1, 'g1f3'),
        (2, 'g8f6'),
        (1, 'f3g1'),
        (2, 'f6g8'),
      ]) {
        await game.drag(id, move);
      }
    }

    await cycle();
    await game.drag(1, 'g1f3');
    await game.drag(2, 'g8f6');
    await game.drag(1, 'f3g1');
    final claiming = await ScriptGame.load(script, saved: game.stored);
    addTearDown(claiming.dispose);
    await claiming.action(2, 'chess_claim');
    expect(claiming.dialog.title, contains('f6g8'));
    expect(claiming.match['phase'], 'playing');
    await claiming.answer(2, 'claim');
    expect(claiming.match['result'], contains('threefold'));
    expect(claiming.board['f6'], 'bn');
    await game.drag(2, 'f6g8');
    expect(game.match['phase'], 'playing');
    await cycle();
    await cycle();
    expect(game.match['result'], contains('fivefold'));
  });

  test(
    'hot-seat, departures, replacement seats and draw offers work',
    () async {
      final solo = await ScriptGame.load(script, ids: [0]);
      addTearDown(solo.dispose);
      await solo.drag(0, 'e2e4');
      await solo.drag(0, 'e7e5');
      expect(solo.position['turn'], 'w');
      final game = await ScriptGame.load(script, ids: [1, 2, 3]);
      addTearDown(game.dispose);
      await game.leave(2);
      expect(game.buttons(3), ['chess_black']);
      expect(game.state.data.getNote('Chess'), contains('Waiting'));
      await game.drag(1, 'e2e4');
      expect(game.board['e2'], 'wp');
      await game.action(3, 'chess_black');
      await game.drag(1, 'e2e4');
      await game.action(1, 'chess_draw');
      expect(game.match['phase'], 'playing');
      expect(game.dialog.title, contains('White offers a draw'));
      await game.answer(3, 'accept');
      expect(game.match['result'], 'Draw by agreement.');
    },
  );

  test(
    'restores rights and en passant on reload and rejects corrupt storage',
    () async {
      final game = await ScriptGame.load(script);
      addTearDown(game.dispose);
      await game.drag(1, 'e2e4');
      final restored = await ScriptGame.load(script, saved: game.stored);
      addTearDown(restored.dispose);
      expect(restored.position, game.position);
      final corrupt = game.stored;
      (corrupt['chess.match'] as Map)['position'] = {};
      final reset = await ScriptGame.load(script, saved: corrupt);
      addTearDown(reset.dispose);
      expect(reset.board, hasLength(32));
      expect(reset.position['turn'], 'w');
    },
  );

  test(
    'protects the board and note and restores previous bounds on close',
    () async {
      final saved = matchPosition({'a8': 'bk', 'e1': 'wk', 'h1': 'wr'});
      (saved['chess.match'] as Map).addAll(<String, dynamic>{
        'previousMin': {'x': -2, 'y': -3},
        'previousMax': {'x': 12, 'y': 13},
      });
      final game = await ScriptGame.load(script, saved: saved);
      addTearDown(game.dispose);
      expect(
        await game.event(ObjectsRemoved(GlobalVectorDefinition('', 5, 8)), 1),
        isTrue,
      );
      expect(await game.event(NoteChanged('Chess', 'changed'), 1), isTrue);
      expect(await game.event(NoteRemoved('Other'), 1), isFalse);
      await game.plugin.close();
      expect(game.state.table.minCell, const VectorDefinition(-2, -3));
      expect(game.state.table.maxCell, const VectorDefinition(12, 13));
      expect(game.toolbars[0]!.editable, isTrue);
    },
  );

  test(
    'joining a hot-seat game opens Black without resetting the position',
    () async {
      final game = await ScriptGame.load(script, ids: [0]);
      addTearDown(game.dispose);
      await game.drag(0, 'e2e4');
      expect(game.toolbars[0]!.boardHints!.moves, isNotEmpty);
      await game.join(2);
      expect(game.match['hotseat'], isFalse);
      expect((game.match['seats'] as Map)['b'], isNull);
      expect(game.toolbars[0]!.boardHints!.moves, isEmpty);
      expect(game.toolbars[2]!.boardHints!.moves, isEmpty);
      await game.action(2, 'chess_black');
      expect(game.toolbars[2]!.boardHints!.moves, isNotEmpty);
      await game.drag(2, 'e7e5');
      expect(game.board['e4'], 'wp');
      expect(game.board['e5'], 'bp');
    },
  );

  test(
    'checkmate takes precedence at the automatic move-count threshold',
    () async {
      final game = await ScriptGame.load(
        script,
        saved: matchPosition({
          'h8': 'bk',
          'f6': 'wk',
          'g6': 'wq',
        }, halfmove: 149),
      );
      addTearDown(game.dispose);
      await game.drag(1, 'g6g7');
      expect(game.position['halfmove'], 150);
      expect(game.match['result'], 'White wins by checkmate.');
    },
  );

  test('intended-move fifty-move claims do not move the piece', () async {
    final game = await ScriptGame.load(
      script,
      saved: matchPosition({'a8': 'bk', 'e1': 'wk', 'h1': 'wr'}, halfmove: 99),
    );
    addTearDown(game.dispose);
    await game.action(1, 'chess_claim');
    expect(game.dialog.title, contains('fifty-move rule with'));
    await game.answer(1, 'claim');
    expect(game.match['result'], contains('fifty-move'));
    expect(game.board['h1'], 'wr');
    expect(game.board['h2'], isNull);
  });

  test('resignation is permitted during promotion and cannot award a bare king a win', () async {
    final game = await ScriptGame.load(
      script,
      saved: matchPosition({'e1': 'wk', 'e8': 'bk', 'a7': 'wp', 'h8': 'br'}),
    );
    addTearDown(game.dispose);
    await game.drag(1, 'a7a8');
    await game.action(1, 'chess_resign');
    expect(game.dialog.title, 'Resign as White?');
    expect(game.match['phase'], 'playing');
    await game.answer(1, 'resign');
    expect(game.match['result'], 'Black wins by resignation.');
    final bare = await ScriptGame.load(
      script,
      saved: matchPosition({'e1': 'wk', 'e8': 'bk', 'a7': 'wp'}),
    );
    addTearDown(bare.dispose);
    await bare.action(1, 'chess_resign');
    await bare.answer(1, 'resign');
    expect(bare.match['result'], contains('Draw by resignation'));
  });
}
