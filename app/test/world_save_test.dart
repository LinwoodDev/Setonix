import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _WorldStorage extends Fake implements TypedKeyFileSystem<SetonixData> {
  final writes = <SetonixData>[];
  final firstWriteStarted = Completer<void>();
  final finishFirstWrite = Completer<void>();

  @override
  Future<void> updateFile(String key, SetonixData data) async {
    writes.add(data);
    if (writes.length == 1) {
      firstWriteStarted.complete();
      await finishFirstWrite.future;
    }
  }
}

class _FileSystem extends Fake implements SetonixFileSystem {
  @override
  final _WorldStorage worldSystem = _WorldStorage();
}

class _ClosingPlugin extends SetonixPlugin {
  _ClosingPlugin(super.server);

  int collections = 0;

  @override
  Future<void> collectState() async {
    collections++;
  }

  @override
  Future<void> close() async {
    // Chess restores the board bounds before its last script call finishes.
    await server.sendEvent(
      TableBoundsChanged('', maxCell: const VectorDefinition(5, 6)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    server.setScriptState('game', '{"round":3}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WorldBloc bloc;
  late _WorldStorage storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = NetworkService(settings);
    final multiplayer = MultiplayerCubit(network);
    final fileSystem = _FileSystem();
    bloc = WorldBloc(
      multiplayer: multiplayer,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      fileSystem: fileSystem,
      name: 'world',
    );
    storage = fileSystem.worldSystem;
    addTearDown(() async {
      if (!storage.finishFirstWrite.isCompleted) {
        storage.finishFirstWrite.complete();
      }
      await bloc.close();
      await multiplayer.close();
      network.dispose();
      await settings.close();
    });
  });

  test('a slow closing hook cannot start another script collection', () async {
    storage.finishFirstWrite.complete();
    final plugin = await bloc.pluginSystem.registerPlugin(
      'game',
      _ClosingPlugin.new,
    ) as _ClosingPlugin;

    await Future.wait([bloc.close(), bloc.close()]);

    expect(plugin.collections, 1);
    final saved = storage.writes.last;
    expect(saved.getTable()!.maxCell, const VectorDefinition(5, 6));
    expect(saved.getScriptStates()['game'], '{"round":3}');
  });

  test('an overlapping save waits for the newest script state', () async {
    final first = bloc.save(collectScriptState: false);
    await storage.firstWriteStarted.future;
    bloc.pluginSystem.server.setScriptState('game', '{"turn":2}');
    var secondFinished = false;
    final second = bloc.save().then((_) => secondFinished = true);
    await Future<void>.delayed(Duration.zero);
    final finishedBeforeWrite = secondFinished;
    storage.finishFirstWrite.complete();
    await Future.wait([first, second]);

    expect(finishedBeforeWrite, isFalse);
    expect(storage.writes, hasLength(2));
    expect(storage.writes.last.getScriptStates()['game'], '{"turn":2}');
  });

  test('a slow autosave does not stall the next move or lose it', () async {
    final piece = GameObject(ItemLocation('core', 'pawn'));
    const source = VectorDefinition(5, 7);
    const target = VectorDefinition(5, 5);
    bloc.add(ObjectsChanged(GlobalVectorDefinition('', 5, 7), [piece]));
    await storage.firstWriteStarted.future.timeout(const Duration(seconds: 5));

    final moved = bloc.stream.firstWhere(
      (state) => state.table.getCell(target).objects.isNotEmpty,
    );
    bloc.add(ObjectsChanged(GlobalVectorDefinition('', 5, 7), const []));
    bloc.add(ObjectsChanged(GlobalVectorDefinition('', 5, 5), [piece]));
    final current = await moved.timeout(const Duration(seconds: 2));
    expect(current.table.getCell(source).objects, isEmpty);
    expect(storage.writes, hasLength(1));
    final flush = bloc.save();
    storage.finishFirstWrite.complete();
    await flush;

    expect(storage.writes, hasLength(2));
    final saved = storage.writes.last.getTable()!;
    expect(saved.getCell(source).objects, isEmpty);
    expect(saved.getCell(target).objects, [piece]);
  });

  test('chat, player list and toolbar do not rewrite the world', () async {
    final before = bloc.state.world;
    final updated = bloc.stream.take(3).toList();
    bloc.add(MessageSent(1, 'Hello'));
    bloc.add(
      const ServerStateUpdated(ServerState(players: [PlayerInfo(id: 1)])),
    );
    bloc.add(const ToolbarUpdated(GameToolbar(editable: false)));
    final states = await updated.timeout(const Duration(seconds: 2));
    for (final state in states) {
      expect(state.world.needsSaveSince(before), isFalse);
    }
    expect(storage.writes, isEmpty);
  });
}
