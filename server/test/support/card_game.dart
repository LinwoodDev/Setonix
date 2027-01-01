import 'dart:io';

import 'package:setonix_api/setonix_api.dart';

import 'script_game.dart';

Future<ScriptGame> cardGame(
  String id, {
  Map<String, dynamic>? state,
  Map<String, dynamic>? saved,
  List<int> ids = const [1],
  bool queued = false,
  bool confirmSeats = false,
}) async {
  String read(String file) => File('../app/pack/$file').readAsStringSync();
  final mode = GameModeMapper.fromJson(read('modes/$id.json'));
  var pack = SetonixData.empty();
  for (final name in [...mode.libraries, mode.script!]) {
    pack = pack.setScript(name, read('scripts/$name'));
  }
  final code = pack.getScriptSource(mode.script!, libraries: mode.libraries)!;
  if (state != null) {
    final initial = await ScriptGame.load(
      'math.randomseed(42)\n$code',
      ids: [1],
    );
    try {
      saved = {
        'cards': {...initial.round, 'state': state},
      };
    } finally {
      initial.dispose();
    }
  }
  final game = await ScriptGame.load(
    'math.randomseed(42)\n$code',
    ids: [...ids],
    queued: queued,
    saved: saved,
  );
  if (confirmSeats) {
    final host = ids.reduce((a, b) => a < b ? a : b);
    await game.action(host, 'confirm_seats');
    await game.event(
      DialogCloseRequest(
        game.state.dialogs.single.id,
        GameDialogValue(const {}, 'resume'),
      ),
      host,
    );
  }
  return game;
}

extension CardGame on ScriptGame {
  Map<String, dynamic> get round => stored['cards'] as Map<String, dynamic>;
  Map<String, dynamic> get cards => round['state'] as Map<String, dynamic>;
  String get note => noteFor(players.isEmpty ? 1 : players.first);
  String noteFor(int player) =>
      notes[player]?[round['game']] ??
      (notes.isEmpty ? state.data.getNote(round['game'] as String) : null) ??
      '';
  GameTable tableFor(int player) =>
      toolbars[player]?.boardHints?.view ?? sharedState.table;

  Future<bool> tap(int x, int y, {int player = 1}) =>
      event(CellSwitched(VectorDefinition(x, y)), player);

  Future<bool> move(int x, int y, int tx, int ty, {int player = 1}) => event(
    ObjectsMoved('', [0], VectorDefinition(x, y), VectorDefinition(tx, ty)),
    player,
  );
}
