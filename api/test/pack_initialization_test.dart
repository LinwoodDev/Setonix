import 'package:dart_mappable/dart_mappable.dart';
import 'package:networker/networker.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

class _Assets extends AssetManager {
  final _packs = {
    kCorePackId: SetonixData.empty().setMetadata(
      const FileMetadata(name: 'Core pack'),
    ),
  };

  @override
  Iterable<MapEntry<String, SetonixData>> get packs => _packs.entries;
  @override
  SetonixData? getPack(String key) => _packs[key];
  @override
  bool hasPack(String key) => _packs.containsKey(key);
}

void main() {
  final assets = _Assets();
  final signature = assets.createSignature().values.toList();

  WorldState world(SetonixData data) => WorldState(
    data: data,
    table: data.getTableOrDefault(),
    info: data.getInfoOrDefault(),
  );

  test('player counts are optional, including the cap and recommendation', () {
    expect(GameModeMapper.fromJson('{}').players, isNull);
    final mode = GameModeMapper.fromJson('{"players":{"min":2}}');
    expect(mode.players, ModePlayers(min: 2));
    expect(mode.toMap()['players'], {'min': 2});
    expect(mode.copyWith(players: null).players, isNull);
  });

  test('pack modes preserve player ranges and recommendations', () {
    for (final players in [
      ModePlayers(min: 1, max: 1, recommended: 1),
      ModePlayers(min: 2, max: 5, recommended: 4),
      ModePlayers(min: 2, recommended: 6),
    ]) {
      final pack = SetonixData.empty().setMode(
        'sample',
        GameMode(players: players),
      );
      final saved = SetonixData.fromData(pack.exportAsBytes());
      expect(saved.getMode('sample')!.players, players);
    }
  });

  test('modes reject invalid player ranges and recommendations', () {
    expect(() => ModePlayers(min: 0), throwsRangeError);
    expect(() => ModePlayers(min: 2, max: 1), throwsRangeError);
    expect(() => ModePlayers(min: 2, recommended: 1), throwsRangeError);
    expect(() => ModePlayers(min: 1, max: 2, recommended: 3), throwsRangeError);
    for (final invalid in [
      '{"players":{"max":1}}',
      '{"players":{"min":2,"max":1}}',
      '{"players":{"min":1.5}}',
      '{"players":{"min":1,"recommended":1.3}}',
    ]) {
      expect(
        () => GameModeMapper.fromJson(invalid),
        throwsA(isA<MapperException>()),
      );
    }
  });

  test('existing game modes load their script without any libraries', () {
    final mode = GameModeMapper.fromJson('{"script":"main.lua"}');
    final pack = SetonixData.empty().setScript('main.lua', '-- main');
    expect(mode.libraries, isEmpty);
    expect(pack.getScriptSource(mode.script!), '-- main');
    expect(pack.getScriptSource('missing.lua'), isNull);
  });

  test('a mode rejects missing, external and repeated libraries', () {
    final pack = SetonixData.empty()
        .setScript('main.lua', '-- main')
        .setScript('shared.lua', '-- shared')
        .setScript('other:shared.lua', '-- external');
    for (final libraries in [
      ['missing.lua'],
      ['other:shared.lua'],
      ['../shared.lua'],
      [r'..\shared.lua'],
      ['main.lua'],
      ['shared.lua', 'shared.lua'],
    ]) {
      expect(
        () => pack.getScriptSource('main.lua', libraries: libraries),
        throwsFormatException,
        reason: libraries.join(', '),
      );
    }
  });

  test('creating a sandbox preserves all selected packs', () {
    final data = SetonixData.fromMode(null, packs: {'core', 'custom'});
    final reloaded = SetonixData.fromData(data.exportAsBytes());

    expect(reloaded.getInfoOrDefault().packs, ['core', 'custom']);
    expect(reloaded.getInfoOrDefault().gameMode, isNull);
  });

  test('sandbox join requires the core pack on the client', () async {
    final state = world(SetonixData.fromMode(null, packs: {'core'}));
    final response = await processClientEvent(
      null,
      2,
      state,
      assetManager: assets,
    ) as UpdateServerResponse;
    final event = response.main!.data as WorldInitialized;

    expect(event.info!.packs, ['core']);
    expect(event.packsSignature!.map((pack) => pack.id), ['core']);
    expect(
      () => processServerEvent(event, state, signature: []),
      throwsA(isA<InvalidPacksError>()),
    );
    expect(processServerEvent(event, state, signature: signature).state!.id, 2);
  });

  test(
    'pack changes include signatures and apply to existing empty worlds',
    () async {
      final state = world(SetonixData.empty());
      final response = await processClientEvent(
        PacksChangeRequest(['core', 'core', 'missing']),
        kAuthorityChannel,
        state,
        assetManager: assets,
      ) as UpdateServerResponse;
      final event = response.main!.data as WorldInitialized;

      expect(event.info!.packs, ['core']);
      expect(event.packsSignature!.map((pack) => pack.id), ['core']);
      expect(
        processServerEvent(
          event,
          state,
          signature: signature,
        ).state!.info.packs,
        ['core'],
      );
      expect(
        () => processServerEvent(event, state, signature: []),
        throwsA(isA<InvalidPacksError>()),
      );
    },
  );

  test('sandbox resets include signatures and keep active packs', () async {
    final state = world(SetonixData.fromMode(null, packs: {'core'}));
    final response = await processClientEvent(
      ModeChangeRequest.plain(),
      kAuthorityChannel,
      state,
      assetManager: assets,
    ) as UpdateServerResponse;
    final event = response.main!.data as WorldInitialized;

    expect(event.packsSignature!.map((pack) => pack.id), ['core']);
    expect(
      processServerEvent(event, state, signature: signature).state!.info.packs,
      ['core'],
    );
  });

  test('incomplete pack declarations fail visibly', () {
    final state = world(SetonixData.empty());
    expect(
      () => processServerEvent(
        WorldInitialized(info: const GameInfo(packs: ['core'])),
        state,
        signature: signature,
      ),
      throwsA(isA<InvalidPacksError>()),
    );
    expect(
      processServerEvent(
        WorldInitialized(table: const GameTable()),
        state,
        signature: signature,
      ).state,
      isNotNull,
    );
  });
}
