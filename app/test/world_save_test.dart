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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an overlapping save waits for the newest script state', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = NetworkService(settings);
    final multiplayer = MultiplayerCubit(network);
    final fileSystem = _FileSystem();
    final bloc = WorldBloc(
      multiplayer: multiplayer,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      fileSystem: fileSystem,
      name: 'world',
    );
    final storage = fileSystem.worldSystem;
    addTearDown(() async {
      if (!storage.finishFirstWrite.isCompleted) {
        storage.finishFirstWrite.complete();
      }
      await bloc.close();
      await multiplayer.close();
      network.dispose();
      await settings.close();
    });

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
}
