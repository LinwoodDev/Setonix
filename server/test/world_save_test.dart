import 'dart:async';
import 'dart:io';

import 'package:consoler/consoler.dart';
import 'package:path/path.dart' as p;
import 'package:setonix_server/setonix_server.dart';
import 'package:test/test.dart';

class _InterceptedFile implements File {
  final File delegate;
  final Future<File> Function(File, List<int>, FileMode, bool) write;

  _InterceptedFile(this.delegate, this.write);

  @override
  String get path => delegate.path;

  @override
  Directory get parent => delegate.parent;

  @override
  Future<bool> exists() async => delegate.existsSync();

  @override
  Future<File> rename(String newPath) => delegate.rename(newPath);

  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => write(delegate, bytes, mode, flush);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _interceptWrites(
  Future<void> Function() body,
  Future<File> Function(File, List<int>, FileMode, bool) write,
) {
  final parentZone = Zone.current;
  return IOOverrides.runZoned(
    body,
    createFile: (path) {
      final file = parentZone.run(() => File(path));
      return p.extension(path) == SetonixServer.worldSuffix
          ? _InterceptedFile(file, write)
          : file;
    },
  );
}

class _ClosingPlugin extends SetonixPlugin {
  _ClosingPlugin(super.server);

  @override
  Future<void> close() async {
    server.setScriptState('game', '{"turn":3}');
    await server.sendEvent(
      TableBoundsChanged(
        '',
        minCell: const VectorDefinition(0, 0),
        maxCell: const VectorDefinition(5, 5),
      ),
    );
  }
}

class _SavingPlugin extends SetonixPlugin {
  _SavingPlugin(super.server);

  @override
  Future<void> collectState() async =>
      server.setScriptState('collected', '{"saved":true}');
}

void main() {
  late Directory root;
  late SetonixServer server;
  late WorldBloc world;
  late File snapshot;
  late BufferConsoleOutput output;

  Future<SetonixServer> openServer() async {
    final result = await SetonixServer.load(
      rootPath: root.path,
      consoleOutput: output,
      // These persistence tests don't need an identity database or a listener.
      argsConfig: const SetonixConfig(apiEndpoint: 'https://unused.test'),
    );
    await result.loadWorlds();
    return result;
  }

  Future<SetonixData> readSnapshot() async =>
      SetonixData.fromData(await snapshot.readAsBytes());

  setUp(() async {
    root = await Directory.systemTemp.createTemp('setonix-world-save-');
    addTearDown(() => root.delete(recursive: true));
    output = BufferConsoleOutput();
    server = await openServer();
    addTearDown(server.close);
    world = server.defaultWorld;
    snapshot = File(
      p.join(
        root.path,
        SetonixServer.worldDirectory,
        '${world.worldName}${SetonixServer.worldSuffix}',
      ),
    );
    await world.save(force: true, collectScriptState: false);
    output.clear();
  });

  test(
    'manual save waits for the latest snapshot during another write',
    () async {
      await world.pluginSystem.registerPlugin('test', _SavingPlugin.new);
      final started = Completer<void>();
      final finishFirstWrite = Completer<void>();
      var writes = 0;
      await _interceptWrites(
        () async {
          world.setScriptState('game', '{"turn":1}');
          await started.future.timeout(const Duration(seconds: 5));
          try {
            world.setScriptState('game', '{"turn":2}');
            final command = SaveProgram(server).runAsync('save', []);
            await Future<void>.delayed(Duration.zero);
            final reportedEarly = output.toString().contains('Saved.');
            finishFirstWrite.complete();
            await command;

            expect(reportedEarly, isFalse);
            expect(output.toString(), contains('Saved.'));
            expect(writes, 2);
            expect((await readSnapshot()).getScriptStates(), {
              'game': '{"turn":2}',
              'collected': '{"saved":true}',
            });
          } finally {
            if (!finishFirstWrite.isCompleted) finishFirstWrite.complete();
          }
        },
        (file, bytes, mode, flush) async {
          if (++writes == 1) {
            started.complete();
            await finishFirstWrite.future;
          }
          return file.writeAsBytes(bytes, mode: mode, flush: flush);
        },
      );
    },
  );

  test(
    'a failed write leaves the previous save readable and can be retried',
    () async {
      final before = await snapshot.readAsBytes();
      await _interceptWrites(
        () => expectLater(
          SaveProgram(server).runAsync('save', []),
          throwsA(isA<FileSystemException>()),
        ),
        (file, bytes, mode, flush) async {
          await file.writeAsBytes(
            bytes.take(8).toList(),
            mode: mode,
            flush: flush,
          );
          throw FileSystemException('simulated partial write', file.path);
        },
      );

      expect(await snapshot.readAsBytes(), before);
      expect((await readSnapshot()).getScriptStates(), isEmpty);
      expect(output.toString(), isNot(contains('Saved.')));
      expect(await snapshot.parent.list().map((entry) => entry.path).toList(), [
        snapshot.path,
      ]);

      await SaveProgram(server).runAsync('save', []);
      expect(output.toString(), contains('Saved.'));
      expect((await readSnapshot()).getScriptStates(), isEmpty);
    },
  );

  test(
    'shutdown flushes queued changes and closing hooks before reopening',
    () async {
      await world.pluginSystem.registerPlugin('test', _ClosingPlugin.new);
      final started = Completer<void>();
      final finishFirstWrite = Completer<void>();
      await _interceptWrites(
        () async {
          world.setScriptState('game', '{"turn":1}');
          await started.future.timeout(const Duration(seconds: 5));
          try {
            world.add(MetadataChanged(const FileMetadata(name: 'Older edit')));
            world.add(
              MetadataChanged(const FileMetadata(name: 'Latest world')),
            );
            var closed = false;
            final shutdown = server.close().then((_) => closed = true);
            await Future<void>.delayed(Duration.zero);
            final closedEarly = closed;
            finishFirstWrite.complete();
            await shutdown;
            expect(closedEarly, isFalse);
          } finally {
            if (!finishFirstWrite.isCompleted) finishFirstWrite.complete();
          }
        },
        (file, bytes, mode, flush) async {
          if (!started.isCompleted) {
            started.complete();
            await finishFirstWrite.future;
          }
          return file.writeAsBytes(bytes, mode: mode, flush: flush);
        },
      );

      final reopened = await openServer();
      addTearDown(reopened.close);
      expect(reopened.defaultState.metadata.name, 'Latest world');
      expect(reopened.defaultState.table.maxCell, const VectorDefinition(5, 5));
      expect(reopened.defaultWorld.getScriptState('game'), '{"turn":3}');
    },
  );
}
