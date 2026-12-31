import 'dart:typed_data';

import 'package:dart_mappable/dart_mappable.dart';
import 'package:networker/networker.dart';
import 'package:setonix_api/src/models/toolbar.dart';

import '../models/cell.dart';
import '../models/chat.dart';
import '../models/data.dart';
import '../models/dialog.dart';
import '../models/info.dart';
import '../models/meta.dart';
import '../models/server.dart';
import '../models/table.dart';
import '../models/vector.dart';
import 'event.dart';

part 'state.mapper.dart';

@MappableEnum()
enum WorldOperationMode { figures, boards }

@MappableEnum()
enum GameState { configuration, play }

@MappableClass()
final class WorldState with WorldStateMappable {
  final GameTable table;
  final String tableName;
  final GameInfo info;
  final String? name;
  final Channel id;
  final Map<String, Set<Channel>> teamMembers;
  final Map<String, Set<Channel>> gameRoleMembers;
  final FileMetadata metadata;
  final SetonixData data;
  final List<ChatMessage> messages;
  final List<GameDialog> dialogs;
  final Map<String, Uint8List> images;
  final ServerState serverState;
  final GameState gameState;
  final AuthenticatedRequested? authRequest;
  final GameToolbar toolbar;

  const WorldState({
    this.name,
    this.gameState = GameState.play,
    this.table = const GameTable(),
    this.tableName = '',
    this.info = const GameInfo(),
    this.metadata = const FileMetadata(),
    this.teamMembers = const {},
    this.gameRoleMembers = const {},
    this.messages = const [],
    this.id = kAuthorityChannel,
    this.dialogs = const [],
    this.images = const {},
    this.serverState = const ServerState(),
    this.authRequest,
    this.toolbar = const GameToolbar(),
    required this.data,
  });

  GlobalVectorDefinition toGlobal(VectorDefinition position) =>
      GlobalVectorDefinition.fromLocal(tableName, position);

  bool isCellVisible(GlobalVectorDefinition cell, [Channel? id]) {
    bool isClaimed = false, isMyTeam = false;
    for (final entry in info.teams.entries) {
      final name = entry.key;
      final team = entry.value;
      if (team.claimedCells.contains(cell)) {
        isClaimed = true;
        if (teamMembers[name]?.contains(id ?? this.id) ?? false) {
          isMyTeam = true;
          break;
        }
      }
    }
    return !isClaimed || isMyTeam;
  }

  Set<String> getTeams([Channel? id]) => teamMembers.entries
      .where((entry) => entry.value.contains(id ?? this.id))
      .map((entry) => entry.key)
      .toSet();

  Set<String> getGameRoles([Channel? id]) => gameRoleMembers.entries
      .where((entry) => entry.value.contains(id ?? this.id))
      .map((entry) => entry.key)
      .toSet();

  TableCell protectCell(VectorDefinition cell, [Channel? id]) {
    final cellObject = table.getCell(cell);
    if (cellObject.isEmpty) return cellObject;
    final cellVisible = isCellVisible(toGlobal(cell), id);
    final objects = cellObject.objects
        .map(
          (e) => e.copyWith(
            variation: cellVisible && !e.hidden ? e.variation : null,
          ),
        )
        .toList();
    return cellObject.copyWith(objects: objects);
  }

  GameTable protectTable([Channel? id]) {
    final protectedCells = table.cells.map(
      (key, value) => MapEntry(key, protectCell(key, id)),
    );
    return table.copyWith.cellsBox(content: protectedCells);
  }

  SetonixData save() =>
      data.setTable(table, tableName).setInfo(info).setMetadata(metadata);

  // Only the inputs to save() are persisted. Chat, toolbar and presence
  // updates retain these immutable values and don't need a new archive.
  bool needsSaveSince(WorldState previous) =>
      !identical(data, previous.data) ||
      !identical(table, previous.table) ||
      tableName != previous.tableName ||
      !identical(info, previous.info) ||
      !identical(metadata, previous.metadata);

  GameTable? getTable(String name) =>
      name == tableName ? table : data.getTable(name);
  GameTable getTableOrDefault(String name) =>
      name == tableName ? table : data.getTableOrDefault(name);

  WorldState updateTable(String name, GameTable table) {
    if (name == tableName) return copyWith(table: table);
    return copyWith(data: data.setTable(table, name));
  }

  WorldState mapTable(String name, GameTable Function(GameTable?) mapper) =>
      updateTable(name, mapper(getTable(name)));

  WorldState mapTableOrDefault(
    String name,
    GameTable Function(GameTable) mapper,
  ) => updateTable(name, mapper(getTableOrDefault(name)));

  int calculateLocalSpan(
    VectorDefinition start,
    CellMergeDirection direction,
  ) => table.calculateSpan(start, direction);

  int calculateSpan(
    GlobalVectorDefinition start,
    CellMergeDirection direction,
  ) => getTableOrDefault(start.table).calculateSpan(start.position, direction);

  VectorDefinition getLocalParentCell(VectorDefinition start) =>
      table.getParentCell(start);

  VectorDefinition getParentCell(GlobalVectorDefinition position) =>
      getTableOrDefault(position.table).getParentCell(position.position);
}
