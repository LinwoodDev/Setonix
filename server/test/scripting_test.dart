import 'dart:io';

import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

import 'support/script_game.dart';

class _Assets extends AssetManager {
  SetonixData pack;
  _Assets(this.pack);
  @override
  SetonixData? getPack(String key) => key == 'core' ? pack : null;
  @override
  bool hasPack(String key) => key == 'core';
  @override
  Iterable<MapEntry<String, SetonixData>> get packs => [MapEntry('core', pack)];
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test(
    'scripts turn cells in both directions and can veto user rotation',
    () async {
      final game = await ScriptGame.load(r'''
      local cell = Setonix.cell(2, 1)
      assert(cell:quarterTurns() == 0)
      cell:rotate()
      cell:rotate(2)
      Setonix.send(Setonix.server.events.cellRotated(cell, -1))
      assert(not pcall(function() cell:rotate(0.5) end))
      Setonix.events.block({"cell_rotated"})
    ''');
      addTearDown(game.dispose);
      expect(game.sent.whereType<CellRotated>().map((e) => e.quarterTurns), [
        1,
        2,
        -1,
      ]);
      expect(
        game.sharedState.table
            .getCell(const VectorDefinition(2, 1))
            .quarterTurns,
        2,
      );
      expect(
        await game.event(CellRotated(GlobalVectorDefinition('', 2, 1)), 1),
        isTrue,
      );
    },
  );

  test(
    'a script can stack cards upward across three free-play cells',
    () async {
      final game = await ScriptGame.load(r'''
      Setonix.cell(1, 2):layout({
        type = "StackedCellMergeStrategy",
        startEdge = "bottom",
        visiblePercentage = 40,
      }, 3)
      Setonix.cell(3, 2):layout({type = "StackedCellMergeStrategy"})
    ''');
      addTearDown(game.dispose);
      final table = game.sharedState.table;
      const origin = VectorDefinition(1, 2);
      final merge = table.getCell(origin).merge as StackedCellMergeStrategy;
      expect(merge.startEdge, FigureEdge.bottom);
      expect(merge.visiblePercentage, 40);
      expect(table.getParentCell(const VectorDefinition(1, 0)), origin);
      final defaults =
          table.getCell(const VectorDefinition(3, 2)).merge
              as StackedCellMergeStrategy;
      expect(defaults.startEdge, FigureEdge.top);
      expect(defaults.visiblePercentage, 10);
    },
  );

  test(
    'toolbar keeps free play distinct from an explicitly locked board',
    () async {
      final game = await ScriptGame.load(r'''
      local stacks = {
        type = "StackedCellMergeStrategy",
        firstRow = 0, lastRow = 3,
        startEdge = "right", visiblePercentage = 46,
        spacing = {x = 0.5, y = 0.46},
      }
      Setonix.player(1):setToolbar({boardHints = {
        markers = {{cell = {x = -2, y = 1}, marker = "portal"}},
        stacks = stacks,
      }})
      stacks.firstRow, stacks.lastRow, stacks.spacing = nil, nil, nil
      stacks.startEdge, stacks.visiblePercentage = nil, nil
      Setonix.player(2):setToolbar({boardHints = {moves = {}, stacks = stacks}})
    ''');
      addTearDown(game.dispose);
      BoardHints hints(int id) {
        final packet = ToolbarUpdated(game.toolbars[id]!).toJson();
        return (WorldEventMapper.fromJson(
          packet,
        ) as ToolbarUpdated).toolbar.boardHints!;
      }

      const cell = VectorDefinition(-2, 1);
      expect(hints(1).markerAt(cell), 'portal');
      final stacks = hints(1).stacks!;
      expect(stacks.startEdge, FigureEdge.right);
      expect(stacks.visiblePercentage, 46);
      expect(stacks.firstRow, 0);
      expect(stacks.lastRow, 3);
      expect(stacks.spacing?.x, 0.5);
      expect(stacks.spacing?.y, 0.46);
      final defaults = hints(2).stacks!;
      expect(defaults.startEdge, FigureEdge.top);
      expect(defaults.visiblePercentage, 10);
      expect(defaults.firstRow, isNull);
      expect(defaults.lastRow, isNull);
      expect(defaults.spacing, isNull);
      expect(hints(1).canDrag(cell, 2), isTrue);
      expect(hints(2).canDrag(cell, 0), isFalse);
      expect(hints(2).markerAt(cell), isNull);
    },
  );

  test(
    'the chess pack mode loads its Luau script onto the prepared board',
    () async {
      final mode = GameModeMapper.fromJson(
        File('../app/pack/modes/chess.json').readAsStringSync(),
      );
      final pack = SetonixData.empty()
          .setMode('chess', mode)
          .setScript(
            'chess.luau',
            File('../app/pack/scripts/chess.luau').readAsStringSync(),
          );
      final data = SetonixData.fromMode(pack.getModeItem('chess', 'core'));
      final game = ScriptGame(
        initial: WorldState(data: data, table: data.getTableOrDefault()),
      );
      final system = PluginSystem(server: game);
      addTearDown(() => system.dispose(false));
      expect(
        await system.loadGameMode(_Assets(pack), ItemLocation('core', 'chess')),
        isNotNull,
      );
      expect(game.state.table.cells, hasLength(100));
      expect(
        game.state.table
            .getCell(const VectorDefinition(5, 8))
            .objects
            .single
            .variation,
        'king',
      );
      expect(game.state.data.getNote('Chess'), contains('White to move'));
    },
  );

  test(
    'pack libraries run in order with the main script namespace and storage',
    () async {
      final pack = SetonixData.empty()
          .setMode(
            'sample',
            GameMode(
              script: 'main.luau',
              libraries: ['base.lua', 'shared.luau'],
            ),
          )
          .setScript('base.lua', 'local base = 40 -- no trailing newline')
          .setScript('shared.luau', '''
            local total = base + 2
            assert(Setonix.pluginId() == "core:main.luau")
          ''')
          .setScript('main.luau', '''
            assert(total == 42)
            Setonix.storage.set("result", total)
          ''');
      final game = ScriptGame();
      final system = PluginSystem(server: game);
      addTearDown(() => system.dispose(false));
      expect(
        await system.loadGameMode(
          _Assets(pack),
          ItemLocation('core', 'sample'),
        ),
        isNotNull,
      );
      expect(game.states.keys, ['core:main.luau']);
    },
  );

  test(
    'pack scripts migrate legacy storage independently, including clearing',
    () async {
      final game = ScriptGame();
      game.states['core'] = '{"round":{"version":2}}';
      final system = PluginSystem(server: game);
      addTearDown(() => system.dispose(false));
      final assets = _Assets(
        SetonixData.empty()
            .setScript('blackjack.luau', '''
        assert(Setonix.storage.get("round").version == 2)
        Setonix.storage.set("round", {version = 2})
      ''')
            .setScript('chess.luau', '''
        Setonix.storage.set("round", {version = 1})
      '''),
      );
      await system.loadLuaPluginFromLocation(
        assets,
        ItemLocation('core', 'blackjack.luau'),
      );
      await system.loadLuaPluginFromLocation(
        assets,
        ItemLocation('core', 'chess.luau'),
      );
      await system.loadLuaPluginFromLocation(
        assets,
        ItemLocation('core', 'blackjack.luau'),
      );
      assets.pack = assets.pack.setScript(
        'blackjack.luau',
        'Setonix.storage.clear()',
      );
      await system.loadLuaPluginFromLocation(
        assets,
        ItemLocation('core', 'blackjack.luau'),
      );
      assets.pack = assets.pack.setScript(
        'blackjack.luau',
        'assert(Setonix.storage.get("round") == nil)',
      );
      await system.loadLuaPluginFromLocation(
        assets,
        ItemLocation('core', 'blackjack.luau'),
      );
      expect(
        game.states.keys,
        containsAll(['core', 'core:blackjack.luau', 'core:chess.luau']),
      );
    },
  );

  test(
    'guard cancels before errors and releases its shared action lock',
    () async {
      final game = await ScriptGame.load(r'''
      local lock = {}
      Setonix.events.action("fail", Setonix.events.guard(function() error("expected test failure") end, lock))
      Setonix.events.action("ok", Setonix.events.guard(function()
        Setonix.storage.set("ran", true)
      end, lock))
      Setonix.events.block({"note_changed"}, function(event) return event.name == "Protected" end)
    ''');
      addTearDown(game.dispose);
      expect(await game.action(1, 'fail'), isTrue);
      expect(await game.action(1, 'ok'), isTrue);
      expect(game.stored['ran'], isTrue);
      expect(await game.event(NoteChanged('Protected', 'changed'), 1), isTrue);
      expect(await game.event(NoteChanged('Other', 'changed'), 1), isFalse);
    },
  );

  test('dedicated server routes actions to their own world scripts', () async {
    final directory = await Directory.systemTemp.createTemp(
      'setonix-script-world-',
    );
    final server = await SetonixServer.load(
      rootPath: directory.path,
      argsConfig: const SetonixConfig(autosave: false),
    );
    final world = WorldBloc(SetonixData.empty(), server, 'chess-world');
    var localCalls = 0;
    var defaultCalls = 0;
    await world.pluginSystem.registerPlugin('test', (interface) {
      final plugin = SetonixPlugin(interface);
      plugin.eventSystem.on<MessageRequest>((event) {
        localCalls++;
        event.cancel();
      });
      return plugin;
    });
    await server.defaultWorld.pluginSystem.registerPlugin('test', (interface) {
      final plugin = SetonixPlugin(interface);
      plugin.eventSystem.on<MessageRequest>((event) {
        defaultCalls++;
        event.cancel();
      });
      return plugin;
    });
    addTearDown(() async {
      await world.close();
      await server.close();
      await directory.delete(recursive: true);
    });
    await world.onClientEvent(
      NetworkerPacket(MessageRequest('/move e2e4'), kAuthorityChannel),
    );
    expect(localCalls, 1);
    expect(defaultCalls, 0);
  });
}
