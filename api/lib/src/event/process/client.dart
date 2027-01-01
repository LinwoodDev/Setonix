import 'dart:math';

import 'package:dart_leap/dart_leap.dart';
import 'package:networker/networker.dart';
import 'package:setonix_api/setonix_api.dart';

const _maxTextLength = 2000;
const _maxIdentifierLength = 256;
const _maxImagesPerRequest = 100;
const _maxPacksPerRequest = 128;
const _maxBoardsPerRequest = 256;
const _maxRolesPerRequest = 32;
const _maxBanDuration = Duration(days: 3650);

bool _isReasonableIdentifier(String value) =>
    value.isNotEmpty && value.length <= _maxIdentifierLength;

// The default table uses the empty string as its name.
bool _isValidTableName(String name) =>
    name.isEmpty || _isReasonableIdentifier(name);

bool _isPlausibleBanExpiry(DateTime? expiresAt) {
  if (expiresAt == null) return true;
  final now = DateTime.now();
  return expiresAt.isAfter(now) && !expiresAt.isAfter(now.add(_maxBanDuration));
}

bool _containsCell(WorldState state, String table, VectorDefinition cell) =>
    state.getTableOrDefault(table).containsCell(cell);

bool _hasTable(WorldState state, String table) =>
    table == state.tableName || state.data.getTable(table) != null;

bool isValidClientEvent(
  WorldEvent event,
  Channel channel,
  WorldState state, {
  required AssetManager assetManager,
  ChallengeManager? challengeManager,
  bool allowManagementRequests = false,
}) => switch (event) {
  TeamJoinRequest() =>
    _isReasonableIdentifier(event.team) &&
        state.info.teams.containsKey(event.team),
  TeamLeaveRequest() =>
    _isReasonableIdentifier(event.team) &&
        state.info.teams.containsKey(event.team),
  CellRollRequest() =>
    _containsCell(state, event.cell.table, event.cell.position) &&
        (event.object?.inRange(
              0,
              state
                      .getTableOrDefault(event.cell.table)
                      .getCell(event.cell.position)
                      .objects
                      .length -
                  1,
            ) ??
            true),
  ShuffleCellRequest() =>
    _containsCell(state, event.cell.table, event.cell.position) &&
        state
            .getTableOrDefault(event.cell.table)
            .cells
            .containsKey(event.cell.position),
  ObjectsSpawned() =>
    event.objects.keys.every(
          (cell) => _containsCell(state, event.table, cell),
        ) &&
        event.objects.values.expand((e) => e).every((e) {
          final figure = assetManager.getFigure(e.asset);
          return figure != null &&
              (e.variation == null ||
                  figure.variations.containsKey(e.variation));
        }),
  ObjectsMoved() =>
    _containsCell(state, event.table, event.from) &&
        _containsCell(state, event.table, event.to) &&
        event.from != event.to &&
        event.objects.every(
          (e) => e.inRange(
            0,
            state
                    .getTableOrDefault(event.table)
                    .getCell(event.from)
                    .objects
                    .length -
                1,
          ),
        ),
  CellRotated() =>
    event.isValidFor(state) && state.isCellVisible(event.cell, channel),
  ObjectsRemoved() => event.isValidFor(state),
  CellHideChanged() =>
    _containsCell(state, event.cell.table, event.cell.position) &&
        (event.object?.inRange(
              0,
              state
                      .getTableOrDefault(event.cell.table)
                      .getCell(event.cell.position)
                      .objects
                      .length -
                  1,
            ) ??
            true),
  ObjectIndexChanged() =>
    event.index.inRange(
          0,
          state
                  .getTableOrDefault(event.cell.table)
                  .getCell(event.cell.position)
                  .objects
                  .length -
              1,
        ) &&
        _containsCell(state, event.cell.table, event.cell.position),
  CellMergeStrategyChanged() => event.isValidFor(state),
  TableBoundsChanged() => _hasTable(state, event.table),
  TeamRemoved() => state.info.teams.containsKey(event.team),
  PacksChangeRequest() =>
    (channel == kAuthorityChannel || allowManagementRequests) &&
        event.packs.length <= _maxPacksPerRequest &&
        event.packs.every(_isReasonableIdentifier),
  MessageRequest() =>
    event.message.isNotEmpty && event.message.length <= _maxTextLength,
  KickPlayerRequest() =>
    (channel == kAuthorityChannel || allowManagementRequests) &&
        (event.reason?.length ?? 0) <= _maxTextLength,
  BanPlayerRequest() =>
    (channel == kAuthorityChannel || allowManagementRequests) &&
        (event.reason?.length ?? 0) <= _maxTextLength &&
        _isPlausibleBanExpiry(event.expiresAt),
  UnbanPlayerRequest() =>
    (channel == kAuthorityChannel || allowManagementRequests) &&
        _isReasonableIdentifier(event.userId),
  PlayerNameChangeRequest() =>
    (event.player == channel ||
            channel == kAuthorityChannel ||
            allowManagementRequests) &&
        event.name == event.name.trim() &&
        _isReasonableIdentifier(event.name),
  ServerRoleChangeRequest() =>
    (channel == kAuthorityChannel || allowManagementRequests) &&
        event.roles.length <= _maxRolesPerRequest &&
        event.roles.every(_isReasonableIdentifier),
  GameRolesChangeRequest() =>
    (channel == kAuthorityChannel || allowManagementRequests) &&
        event.roles.length <= _maxRolesPerRequest &&
        event.roles.every(_isReasonableIdentifier),
  BoardsSpawnRequest() =>
    _isValidTableName(event.table) &&
        event.assets.length <= _maxBoardsPerRequest &&
        event.assets.values.expand((e) => e).length <= _maxBoardsPerRequest &&
        event.assets.keys.every(
          (cell) => _containsCell(state, event.table, cell),
        ),
  BoardMoveRequest() =>
    _isValidTableName(event.table) &&
        _containsCell(state, event.table, event.from) &&
        _containsCell(state, event.table, event.to) &&
        event.from != event.to &&
        event.index.inRange(
          0,
          state
                  .getTableOrDefault(event.table)
                  .getCell(event.from)
                  .tiles
                  .length -
              1,
        ),
  ModeChangeRequest() =>
    channel == kAuthorityChannel || allowManagementRequests,
  DialogCloseRequest() => _isReasonableIdentifier(event.id),
  ImagesRequest() =>
    event.ids.length <= _maxImagesPerRequest &&
        event.ids.every(_isReasonableIdentifier),
  ToolbarActionRequest() => _isReasonableIdentifier(event.actionId),
  _ => true,
};

sealed class ServerResponse {
  const ServerResponse();
}

class KickServerResponse extends ServerResponse {
  final KickMessage message;
  final Set<Channel> kicked;

  const KickServerResponse(this.message, {this.kicked = const {}});
}

bool _hasHiddenFace(GameObject object) =>
    object.hidden && object.variation != null;

List<GameObject> _protectObjects(List<GameObject> objects) => [
  for (final object in objects)
    _hasHiddenFace(object) ? object.copyWith(variation: null) : object,
];

// Join snapshots are already protected per player. A mode change can send
// the original table directly, so redact any remaining hidden faces too.
GameTable _protectSnapshot(GameTable table) {
  Map<VectorDefinition, TableCell>? cells;
  for (final entry in table.cells.entries) {
    final cell = entry.value;
    if (!cell.objects.any(_hasHiddenFace)) continue;
    cells ??= Map.of(table.cells);
    cells[entry.key] = cell.copyWith(objects: _protectObjects(cell.objects));
  }
  return cells == null ? table : table.copyWith.cellsBox(content: cells);
}

ServerWorldEvent protectServerEvent(ServerWorldEvent event) => switch (event) {
  WorldInitialized(table: final table?) => event.copyWith(
    table: _protectSnapshot(table),
  ),
  ObjectsSpawned() => event.copyWith(
    objects: event.objects.map(
      (cell, objects) => MapEntry(cell, _protectObjects(objects)),
    ),
  ),
  ObjectsChanged() => event.copyWith(objects: _protectObjects(event.objects)),
  _ => event,
};

// StringNetworkerPlugin transports one byte per code unit. Escaping each
// UTF-16 unit separately keeps supplementary characters as JSON surrogate
// pairs and lets existing clients decode the same ASCII wire format.
final _nonAsciiCodeUnit = RegExp(r'[^\x00-\x7f]');

String encodeNetworkEvent(WorldEvent event) {
  final outgoing = event is ServerWorldEvent
      ? protectServerEvent(event)
      : event;
  final json = outgoing.toJson();
  return json.replaceAllMapped(_nonAsciiCodeUnit, (match) {
    final unit = json.codeUnitAt(match.start);
    return '\\u${unit.toRadixString(16).padLeft(4, '0')}';
  });
}

class UpdateServerResponse extends ServerResponse {
  final NetworkerPacket<ServerWorldEvent>? main;
  final Set<Channel> needsUpdate;

  UpdateServerResponse(this.main, [this.needsUpdate = const {}]);
  UpdateServerResponse.builder(
    ServerWorldEvent? event, [
    Channel channel = kAnyChannel,
    this.needsUpdate = const {},
  ]) : main = event == null ? null : NetworkerPacket(event, channel);

  List<NetworkerPacket<ServerWorldEvent>> buildPackets(
    WorldState state,
    Iterable<Channel> connected,
  ) {
    return [?main, ...buildUpdatePackets(state, connected)];
  }

  List<NetworkerPacket<WorldInitialized>> buildUpdatePackets(
    WorldState state,
    Iterable<Channel> connected,
  ) => buildUpdatePacketsFor(state, connected, needsUpdate);

  List<NetworkerPacket<WorldInitialized>> buildUpdatePacketsFor(
    WorldState state,
    Iterable<Channel> connected,
    Set<Channel>? needsUpdate,
  ) {
    needsUpdate ??= this.needsUpdate;
    if (needsUpdate.isEmpty) return [];
    final packets = <NetworkerPacket<WorldInitialized>>[];
    for (final channel in connected) {
      if (needsUpdate.contains(channel) || needsUpdate.contains(kAnyChannel)) {
        packets.add(
          NetworkerPacket(
            WorldInitialized(table: state.protectTable(channel)),
            channel,
          ),
        );
      }
    }
    return packets;
  }
}

Set<Channel> _hybridNeedsUpdate(
  HybridWorldEvent event,
  WorldState state,
  Channel channel,
) => switch (event) {
  TeamRemoved() => {kAnyChannel},
  CellHideChanged() => {kAnyChannel},
  _ => {},
};

Future<ServerResponse?> processClientEvent(
  WorldEvent? event,
  Channel channel,
  WorldState state, {
  required AssetManager assetManager,
  bool allowServerEvents = false,
  bool allowManagementRequests = false,
  ChallengeManager? challengeManager,
  UserManager? userManager,
}) async {
  AuthenticatedRequested authenticationRequest(
    AuthenticationChallenge challenge,
  ) => AuthenticatedRequested(
    challenge: challenge.nonce,
    serverId: challenge.serverId,
    channel: challenge.channel,
    issuedAt: challenge.issuedAt,
    expiresAt: challenge.expiresAt,
  );

  ServerResponse authenticationFailed() {
    final challenge = challengeManager?.registerFailedAttempt(channel);
    if (challenge == null) {
      return const KickServerResponse(
        KickMessage(reason: KickReason.challengeFailed),
      );
    }
    return UpdateServerResponse.builder(
      authenticationRequest(challenge),
      channel,
    );
  }

  buildInitialize() => WorldInitialized(
    table: state.protectTable(channel),
    info: state.info,
    id: channel,
    packsSignature: assetManager
        .createSignature(state.info.packs.toSet())
        .values
        .toList(),
    teamMembers: state.teamMembers,
    gameRoleMembers: state.gameRoleMembers,
  );

  if (event == null) {
    if (challengeManager != null) {
      final challenge = challengeManager.generateNewChallenge(channel);
      return UpdateServerResponse.builder(
        authenticationRequest(challenge),
        channel,
      );
    }
    await userManager?.addUser(channel);
    return UpdateServerResponse.builder(buildInitialize(), channel);
  }
  if (!isValidClientEvent(
    event,
    channel,
    state,
    assetManager: assetManager,
    allowManagementRequests: allowManagementRequests,
  )) {
    return null;
  }
  switch (event) {
    case HybridWorldEvent():
      return UpdateServerResponse.builder(
        event,
        kAnyChannel,
        _hybridNeedsUpdate(event, state, channel),
      );
    case LocalWorldEvent():
      return null;
    case ServerWorldEvent():
      return allowServerEvents
          ? UpdateServerResponse.builder(event, kAnyChannel)
          : null;
    case TeamJoinRequest(team: final team):
      return UpdateServerResponse.builder(
        TeamJoined(channel, team),
        kAnyChannel,
        {channel},
      );
    case TeamLeaveRequest(team: final team):
      return UpdateServerResponse.builder(
        TeamLeft(channel, team),
        kAnyChannel,
        {channel},
      );
    case CellRollRequest():
      final table = state.getTableOrDefault(event.cell.table);
      var cell = table.getCell(event.cell.position);
      final random = Random.secure();
      GameObject roll(GameObject object) {
        final figure = assetManager.getFigure(object.asset);
        if (figure == null || !figure.rollable) return object;
        final variations = figure.variations.keys.toList();
        if (variations.isEmpty) return object;
        final picked = variations[random.nextInt(variations.length)];
        return object.copyWith(variation: picked);
      }
      final objectIndex = event.object;
      List<GameObject> objects;
      if (objectIndex != null) {
        final object = cell.objects[objectIndex];
        objects = List<GameObject>.from(cell.objects)
          ..[objectIndex] = roll(object);
      } else {
        objects = cell.objects.map(roll).toList();
      }
      return UpdateServerResponse.builder(
        ObjectsChanged(event.cell, objects),
        kAnyChannel,
      );
    case ShuffleCellRequest():
      final table = state.getTableOrDefault(event.cell.table);
      final cell = table.cells[event.cell.position];
      if (cell == null) return null;
      final positions = List<int>.generate(cell.objects.length, (i) => i)
        ..shuffle(Random.secure());
      return UpdateServerResponse.builder(
        CellShuffled(event.cell, positions),
        kAnyChannel,
      );
    case PacksChangeRequest():
      final packs = event.packs.where(assetManager.hasPack).toSet();
      return UpdateServerResponse.builder(
        WorldInitialized(
          info: state.info.copyWith(packs: packs.toList()),
          packsSignature: assetManager.createSignature(packs).values.toList(),
        ),
      );
    case MessageRequest():
      return UpdateServerResponse.builder(
        MessageSent(channel, event.message),
        kAnyChannel,
      );
    case BoardsSpawnRequest():
      final tiles = <VectorDefinition, List<BoardTile>>{};
      for (final (cell, asset) in event.assets.entries.expand(
        (e) => e.value.map((l) => (e.key, l)),
      )) {
        final definition = assetManager.getBoard(asset);
        if (definition == null) return null;
        final size = definition.tiles;
        for (var x = 0; x < size.x; x++) {
          for (var y = 0; y < size.y; y++) {
            final tile = VectorDefinition(x, y);
            final position = cell + tile;
            tiles.putIfAbsent(position, () => []).add(BoardTile(asset, tile));
          }
        }
      }
      return UpdateServerResponse.builder(
        BoardTilesSpawned(event.table, tiles),
        kAnyChannel,
      );
    case BoardRemoveRequest():
      final table = state.getTableOrDefault(event.position.table);
      final cell = table.getCell(event.position.position);
      final currentObject = cell.tiles[event.index];
      final definition = assetManager.getBoard(currentObject.asset);
      final size = definition?.tiles ?? VectorDefinition.one;
      final newTiles = <VectorDefinition, List<BoardTile>>{};
      for (var x = 0; x < size.x; x++) {
        for (var y = 0; y < size.y; y++) {
          final position = VectorDefinition(
            x + event.position.x - currentObject.tile.x,
            y + event.position.y - currentObject.tile.y,
          );
          final cell = table.getCell(position);
          final index = cell.tiles.indexWhere(
            (e) =>
                e.asset == currentObject.asset &&
                e.tile.x == x &&
                e.tile.y == y,
          );
          if (index != -1) {
            final newTilesList = List<BoardTile>.from(cell.tiles)
              ..removeAt(index);
            newTiles[position] = newTilesList;
          }
        }
      }
      return UpdateServerResponse.builder(
        BoardTilesChanged(event.position.table, newTiles),
        kAnyChannel,
      );
    case BoardMoveRequest():
      final table = state.getTableOrDefault(event.table);
      final from = table.getCell(event.from);
      final currentObject = from.tiles[event.index];
      final definition = assetManager.getBoard(currentObject.asset);
      final size = definition?.tiles ?? VectorDefinition.one;
      final newTiles = <VectorDefinition, List<BoardTile>>{};
      for (var x = 0; x < size.x; x++) {
        for (var y = 0; y < size.y; y++) {
          final fromPosition = VectorDefinition(
            x + event.from.x - currentObject.tile.x,
            y + event.from.y - currentObject.tile.y,
          );
          final toPosition = fromPosition + event.to - event.from;
          final tiles =
              newTiles[fromPosition] ?? table.getCell(fromPosition).tiles;
          final index = tiles.indexWhere(
            (e) =>
                e.asset == currentObject.asset &&
                e.tile.x == x &&
                e.tile.y == y,
          );
          if (index != -1) {
            final newTilesList = List<BoardTile>.from(tiles)..removeAt(index);
            newTiles[fromPosition] = newTilesList;
            newTiles
                .putIfAbsent(
                  toPosition,
                  () => List<BoardTile>.from(table.getCell(toPosition).tiles),
                )
                .add(BoardTile(currentObject.asset, VectorDefinition(x, y)));
          }
        }
      }
      return UpdateServerResponse.builder(
        BoardTilesChanged(event.table, newTiles),
        kAnyChannel,
      );
    case DialogCloseRequest():
      return UpdateServerResponse.builder(
        DialogsClosed.single(event.id),
        channel,
      );
    case ImagesRequest():
      return UpdateServerResponse.builder(
        ImagesUpdated(
          Map.fromEntries(
            event.ids.map((e) {
              final image = state.images[e];
              if (image == null) return null;
              return MapEntry(e, image);
            }).nonNulls,
          ),
        ),
        channel,
      );
    case ModeChangeRequest():
      final location = event.location;
      final mode = location == null ? null : assetManager.getModeItem(location);
      final initialized = WorldInitialized.fromMode(mode, state);
      return UpdateServerResponse.builder(
        initialized.copyWith(
          packsSignature: assetManager
              .createSignature(initialized.info!.packs.toSet())
              .values
              .toList(),
        ),
        kAnyChannel,
      );
    case AuthenticateRequest():
      final challenge = challengeManager?.getChallenge(channel);
      if (challenge == null || challengeManager == null) {
        return const KickServerResponse(
          KickMessage(reason: KickReason.challengeFailed),
        );
      }
      if (!event.hasValidLengths) return authenticationFailed();
      bool verified;
      try {
        verified = await event.verify(challenge);
      } catch (_) {
        verified = false;
      }
      if (!verified) {
        return authenticationFailed();
      }
      challengeManager.removeChallenge(channel);
      SetonixUser? user;
      try {
        user = await userManager?.addUser(
          channel,
          generateFingerprint(event.publicKey),
        );
      } catch (e) {
        if (e is KickMessage) {
          return KickServerResponse(e, kicked: {channel});
        } else {
          return KickServerResponse(
            KickMessage(reason: KickReason.notRegistered),
          );
        }
      }
      if (user == null) {
        final newChallenge = challengeManager.generateNewChallenge(channel);
        return UpdateServerResponse.builder(
          authenticationRequest(newChallenge),
          channel,
        );
      }
      return UpdateServerResponse.builder(buildInitialize(), channel);
    case PlayerNameChangeRequest(:final player, :final name):
      if (userManager != null) {
        await userManager.changeName(player, name);
      }
      return UpdateServerResponse.builder(null);
    case ToolbarActionRequest():
    case KickPlayerRequest():
    case BanPlayerRequest():
    case UnbanPlayerRequest():
    case ServerRoleChangeRequest():
    case GameRolesChangeRequest():
      return UpdateServerResponse.builder(null);
  }
}
