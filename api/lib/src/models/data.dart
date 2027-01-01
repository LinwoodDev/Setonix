import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:lw_file_system_api/lw_file_system_api.dart';

import 'background.dart';
import 'deck.dart';
import 'info.dart';
import 'meta.dart';
import 'mode.dart';
import 'definition.dart';
import 'table.dart';
import 'translation.dart';
import 'vector.dart';

const kPackMetadataPath = 'pack.json';
const kPackInfoPath = 'info.json';
const kPackDecksPath = 'decks';
const kPackFiguresPath = 'figures';
const kPackBoardsPath = 'boards';
const kPackTexturesPath = 'textures';
const kPackTranslationsPath = 'translations';
const kPackBackgroundsPath = 'backgrounds';
const kPackScriptsPath = 'scripts';
const kPackModesPath = 'modes';
const kPackAccountsPath = 'accounts';

const kGameTablePath = 'tables';
const kGameTeamPath = 'teams.json';
const kGameNotesPath = 'notes';
const kGameScriptStatePath = 'script_state';

class SetonixData extends ArchiveData<SetonixData> {
  final String identifier;

  SetonixData(super.archive, {super.state, this.identifier = ''});
  SetonixData.empty() : identifier = '', super.empty();

  SetonixData.fromData(super.data, [String? identifier])
    : identifier = identifier ?? createPackIdentifier(data),
      super.fromBytes();

  factory SetonixData.fromMode(
    PackItem<GameMode>? mode, {
    Set<String> packs = const {},
  }) {
    var data = SetonixData.empty().setInfo(
      GameInfo(
        packs: {...packs, ?mode?.namespace}.toList(),
        gameMode: mode?.location,
        teams: mode?.item.teams ?? {},
      ),
    );
    if (mode == null) return data;
    for (final entry in mode.item.tables.entries) {
      data = data.setTable(entry.value, entry.key);
    }
    return data;
  }

  GameTable? getTable([String name = '']) {
    final data = getAsset('$kGameTablePath/$name.json');
    if (data == null) return null;
    final content = utf8.decode(data);
    return GameTableMapper.fromJson(content);
  }

  GameTable getTableOrDefault([String name = '']) =>
      getTable(name) ?? GameTable();

  SetonixData setTable(GameTable table, [String name = '']) =>
      setAsset('$kGameTablePath/$name.json', utf8.encode(table.toJson()));

  SetonixData removeTable(String name) =>
      removeAsset('$kGameTablePath/$name.json');

  Iterable<String> getTables() => getAssets(kGameTablePath, true);

  String? getNote(String name) {
    final data = getAsset('$kGameNotesPath/$name.md');
    if (data == null) return null;
    return utf8.decode(data);
  }

  SetonixData setNote(String name, String content) =>
      setAsset('$kGameNotesPath/$name.md', utf8.encode(content));

  SetonixData removeNote(String name) =>
      removeAsset('$kGameNotesPath/$name.md');

  Iterable<String> getNotes() => getAssets(kGameNotesPath, true);

  String _scriptStatePath(String plugin) =>
      '$kGameScriptStatePath/${base64Url.encode(utf8.encode(plugin))}.json';

  Map<String, String> getScriptStates() => Map.fromEntries(
    getAssets(kGameScriptStatePath, true).map((encoded) {
      try {
        final plugin = utf8.decode(base64Url.decode(encoded));
        return MapEntry(plugin, getScriptState(plugin));
      } catch (_) {
        return null;
      }
    }).nonNulls,
  );

  String getScriptState(String plugin) {
    final data = getAsset(_scriptStatePath(plugin));
    if (data == null) return '{}';
    return utf8.decode(data);
  }

  SetonixData setScriptState(String plugin, String state) =>
      setAsset(_scriptStatePath(plugin), utf8.encode(state));

  SetonixData removeScriptState(String plugin) =>
      removeAsset(_scriptStatePath(plugin));

  SetonixData setScriptStates(Map<String, String> states) {
    var data = this;
    for (final entry in states.entries) {
      data = data.setScriptState(entry.key, entry.value);
    }
    return data;
  }

  FileMetadata? getMetadata() {
    final data = getAsset(kPackMetadataPath);
    if (data == null) {
      return null;
    }
    final content = utf8.decode(data);
    return FileMetadataMapper.fromJson(content);
  }

  GameInfo? getInfo() {
    final data = getAsset(kPackInfoPath);
    if (data == null) return null;
    final content = utf8.decode(data);
    return GameInfoMapper.fromJson(content);
  }

  GameInfo getInfoOrDefault() => getInfo() ?? const GameInfo();

  SetonixData setInfo(GameInfo info) =>
      setAsset(kPackInfoPath, utf8.encode(info.toJson()));

  FileMetadata getMetadataOrDefault() => getMetadata() ?? const FileMetadata();

  Iterable<String> getDecks() => getAssets(kPackDecksPath, true);

  DeckDefinition? getDeck(String id) {
    try {
      final data = getAsset('$kPackDecksPath/$id.json');
      if (data == null) return null;
      final content = utf8.decode(data);
      return DeckDefinitionMapper.fromJson(content);
    } catch (_) {
      return null;
    }
  }

  PackItem<DeckDefinition>? getDeckItem(String id, [String namespace = '']) =>
      PackItem.wrap(
        pack: this,
        namespace: namespace,
        id: id,
        item: getDeck(id),
      );

  Iterable<PackItem<DeckDefinition>> getDeckItems([String namespace = '']) =>
      getDecks().map((e) => getDeckItem(e, namespace)).nonNulls;

  Iterable<String> getFigures() => getAssets('$kPackFiguresPath/', true);

  FigureDefinition? getFigure(String id) {
    try {
      final data = getAsset('$kPackFiguresPath/$id.json');
      if (data == null) return null;
      final content = utf8.decode(data);
      return FigureDefinitionMapper.fromJson(content);
    } catch (_) {
      return null;
    }
  }

  PackItem<FigureDefinition>? getFigureItem(
    String id, [
    String namespace = '',
  ]) => PackItem.wrap(
    pack: this,
    namespace: namespace,
    id: id,
    item: getFigure(id),
  );

  Iterable<PackItem<FigureDefinition>> getFigureItems([
    String namespace = '',
  ]) => getFigures().map((e) => getFigureItem(e, namespace)).nonNulls;

  Iterable<String> getBoards() => getAssets(kPackBoardsPath, true);

  Iterable<PackItem<BoardDefinition>> getBoardItems([String namespace = '']) =>
      getBoards().map((e) => getBoardItem(e, namespace)).nonNulls;

  BoardDefinition? getBoard(String id) {
    try {
      final data = getAsset('$kPackBoardsPath/$id.json');
      if (data == null) return null;
      final content = utf8.decode(data);
      return BoardDefinitionMapper.fromJson(content);
    } catch (e) {
      return null;
    }
  }

  PackItem<BoardDefinition>? getBoardItem(String id, [String namespace = '']) =>
      PackItem.wrap(
        pack: this,
        namespace: namespace,
        id: id,
        item: getBoard(id),
      );

  SetonixData removeBoard(String id) =>
      removeAsset('$kPackBoardsPath/$id.json');

  SetonixData setBoard(String id, BoardDefinition definition) =>
      setAsset('$kPackBoardsPath/$id.json', utf8.encode(definition.toJson()));

  Iterable<String> getBackgrounds() =>
      getAssets('$kPackBackgroundsPath/', true);

  BackgroundDefinition? getBackground(String id) {
    try {
      final data = getAsset('$kPackBackgroundsPath/$id.json');
      if (data == null) return null;
      final content = utf8.decode(data);
      return BackgroundDefinitionMapper.fromJson(content);
    } catch (_) {
      return null;
    }
  }

  PackItem<BackgroundDefinition>? getBackgroundItem(
    String id, [
    String namespace = '',
  ]) => PackItem.wrap(
    pack: this,
    namespace: namespace,
    id: id,
    item: getBackground(id),
  );

  Iterable<PackItem<BackgroundDefinition>> getBackgroundItems([
    String namespace = '',
  ]) => getBackgrounds().map((e) => getBackgroundItem(e, namespace)).nonNulls;

  Uint8List? getTexture(String path) => getAsset('$kPackTexturesPath/$path');

  Iterable<MapEntry<String, PackTranslation>> getAllTranslations() =>
      getAssets(kPackTranslationsPath, true).map((e) {
        final translation = getTranslation(e);
        if (translation == null) return null;
        return MapEntry(e, translation);
      }).nonNulls;

  PackTranslation? getTranslation([String id = kFallbackLocale]) {
    try {
      final data = getAsset('$kPackTranslationsPath/$id.json');
      if (data == null) return null;
      final content = utf8.decode(data);
      return PackTranslationMapper.fromJson(content);
    } catch (_) {
      return null;
    }
  }

  PackTranslation getTranslationOrDefault([String id = kFallbackLocale]) =>
      getTranslation(id) ?? PackTranslation();

  SetonixData setMetadata(FileMetadata metadata) =>
      setAsset(kPackMetadataPath, utf8.encode(metadata.toJson()));

  @override
  SetonixData updateState(ArchiveState state) =>
      SetonixData(archive, state: state);

  TranslationsStore getTranslationsStore({
    String? Function() getLocale = getDefaultLocale,
  }) => TranslationsStore(
    translations: getAllTranslations(),
    getLocale: getLocale,
  );

  SetonixData removeFigure(String figure) =>
      removeAsset('$kPackFiguresPath/$figure.json');

  SetonixData setFigure(String figure, FigureDefinition definition) => setAsset(
    '$kPackFiguresPath/$figure.json',
    utf8.encode(definition.toJson()),
  );

  SetonixData removeDeck(String id) => removeAsset('$kPackDecksPath/$id.json');

  SetonixData setDeck(String id, DeckDefinition definition) =>
      setAsset('$kPackDecksPath/$id.json', utf8.encode(definition.toJson()));

  SetonixData removeBackground(String background) =>
      removeAsset('$kPackBackgroundsPath/$background.json');

  SetonixData setBackground(
    String background,
    BackgroundDefinition definition,
  ) => setAsset(
    '$kPackBackgroundsPath/$background.json',
    utf8.encode(definition.toJson()),
  );

  SetonixData setTranslation(
    PackTranslation translation, [
    String locale = kFallbackLocale,
  ]) => setAsset(
    '$kPackTranslationsPath/$locale.json',
    utf8.encode(translation.toJson()),
  );

  Iterable<String> getTextures() => getAssets(kPackTexturesPath);
  Map<String, Uint8List> getTexturesData() => Map.fromEntries(
    getTextures().map((e) {
      final data = getTexture(e);
      if (data == null) return null;
      return MapEntry(e, data);
    }).nonNulls,
  );

  SetonixData setTexture(String texture, Uint8List data) =>
      setAsset('$kPackTexturesPath/$texture', data);

  SetonixData removeTexture(String texture) =>
      removeAsset('$kPackTexturesPath/$texture');

  // ZIP directory entries otherwise appear as an empty choice in the editor.
  Iterable<String> getScripts() =>
      getAssets(kPackScriptsPath, false).where((id) => id.isNotEmpty);

  String? getScript(String id) {
    final data = getAsset('$kPackScriptsPath/$id');
    if (data == null) return null;
    return utf8.decode(data);
  }

  /// Builds one Luau chunk so the main script can use locals from its libraries.
  String? getScriptSource(String id, {List<String> libraries = const []}) {
    final main = getScript(id);
    if (main == null || libraries.isEmpty) return main;
    final included = {id};
    final source = StringBuffer();
    for (final name in libraries) {
      if (name.contains(RegExp(r'[:/\\]')) ||
          !(name.endsWith('.lua') || name.endsWith('.luau')) ||
          !included.add(name)) {
        throw FormatException('Invalid or repeated script library "$name"');
      }
      final library = getScript(name);
      if (library == null) {
        throw FormatException('Missing script library "$name"');
      }
      source.writeln(library);
    }
    source.write(main);
    return source.toString();
  }

  SetonixData setScript(String id, String content) =>
      setAsset('$kPackScriptsPath/$id', utf8.encode(content));

  SetonixData removeScript(String id) => removeAsset('$kPackScriptsPath/$id');

  Iterable<String> getModes() =>
      getAssets(kPackModesPath, true).where((id) => id.isNotEmpty);

  GameMode? getMode(String id) {
    try {
      final data = getAsset('$kPackModesPath/$id.json');
      if (data == null) return null;
      final content = utf8.decode(data);
      return GameModeMapper.fromJson(content);
    } catch (_) {
      return null;
    }
  }

  PackItem<GameMode>? getModeItem(String id, [String namespace = '']) =>
      PackItem.wrap(
        pack: this,
        namespace: namespace,
        id: id,
        item: getMode(id),
      );

  Map<String, GameMode> getModesData() => Map.fromEntries(
    getModes().map((e) {
      final mode = getMode(e);
      if (mode == null) return null;
      return MapEntry(e, mode);
    }).nonNulls,
  );

  SetonixData setMode(String id, GameMode mode) =>
      setAsset('$kPackModesPath/$id.json', utf8.encode(mode.toJson()));

  SetonixData removeMode(String id) => removeAsset('$kPackModesPath/$id.json');
}

class SetonixFile {
  final String identifier;
  final Uint8List data;

  SetonixFile(this.data, [String? identifier])
    : identifier = identifier ?? createPackIdentifier(data);

  SetonixData load() => SetonixData.fromData(data, identifier);
}

String createPackIdentifier(List<int> data) {
  final hash = sha512256.convert(data);
  return base64Encode(hash.bytes);
}

final class PackItem<T> {
  final SetonixData pack;
  final ItemLocation location;
  final T item;

  PackItem({required this.pack, required this.location, required this.item});

  factory PackItem.fromRaw({
    required SetonixData pack,
    required String namespace,
    required String path,
    required T item,
  }) =>
      PackItem(item: item, pack: pack, location: ItemLocation(namespace, path));

  static PackItem<T>? wrap<T>({
    required SetonixData pack,
    required String namespace,
    T? item,
    String? id,
  }) {
    if (item == null || id == null) return null;
    return PackItem(
      pack: pack,
      location: ItemLocation(namespace, id),
      item: item,
    );
  }

  String get namespace => location.namespace;
  String get id => location.id;

  PackItem<E> withItem<E>(E item) =>
      PackItem(pack: pack, location: location, item: item);
}
