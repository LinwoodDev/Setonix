part of 'event.dart';

@MappableClass()
sealed class HybridWorldEvent extends WorldEvent
    with HybridWorldEventMappable
    implements ClientWorldEvent, ServerWorldEvent {}

@MappableClass()
final class CellSwitched extends HybridWorldEvent with CellSwitchedMappable {
  final VectorDefinition? cell;
  final bool selected, teleport;

  CellSwitched(this.cell, {this.selected = true, this.teleport = false});
}

@MappableClass()
final class BackgroundChanged extends HybridWorldEvent
    with BackgroundChangedMappable {
  final ItemLocation background;

  BackgroundChanged(this.background);
}

@MappableClass()
final class TableBoundsChanged extends HybridWorldEvent
    with TableBoundsChangedMappable {
  final String table;
  final VectorDefinition? minCell, maxCell;

  TableBoundsChanged(this.table, {this.minCell, this.maxCell});
}

@MappableClass()
final class ObjectsSpawned extends HybridWorldEvent
    with ObjectsSpawnedMappable {
  final String table;
  final Map<VectorDefinition, List<GameObject>> objects;

  ObjectsSpawned(this.table, [this.objects = const {}]);
  ObjectsSpawned.single(GlobalVectorDefinition cell, List<GameObject> objects)
    : objects = {cell.position: objects},
      table = cell.table;

  ObjectsSpawned.singleObject(GlobalVectorDefinition cell, GameObject object)
    : objects = {
        cell.position: [object],
      },
      table = cell.table;

  ObjectsSpawned addObjects(int x, int y, List<GameObject> objects) =>
      addObjectsWithLocation(VectorDefinition(x, y), objects);
  ObjectsSpawned addObjectsWithLocation(
    VectorDefinition location,
    List<GameObject> objects,
  ) => copyWith(
    objects: {
      ...this.objects,
      location: [...?this.objects[location], ...objects],
    },
  );

  ObjectsSpawned addObject(int x, int y, GameObject object) =>
      addObjects(x, y, [object]);

  ObjectsSpawned addObjectWithLocation(
    VectorDefinition location,
    GameObject object,
  ) => addObjectsWithLocation(location, [object]);

  ObjectsSpawned object(
    int x,
    int y,
    ItemLocation asset, {
    String? variation,
    bool hidden = false,
  }) => objectWithLocation(
    VectorDefinition(x, y),
    asset,
    variation: variation,
    hidden: hidden,
  );

  ObjectsSpawned objectWithLocation(
    VectorDefinition location,
    ItemLocation asset, {
    String? variation,
    bool hidden = false,
  }) => addObjectWithLocation(
    location,
    GameObject(asset, variation: variation, hidden: hidden),
  );

  bool inBounds(VectorDefinition start, VectorDefinition end) {
    for (final entry in objects.entries) {
      if (!entry.key.inBounds(start, end)) return false;
    }
    return true;
  }
}

@MappableClass()
final class ObjectsMoved extends HybridWorldEvent with ObjectsMovedMappable {
  final List<int> objects;
  final String table;
  final VectorDefinition from, to;

  ObjectsMoved(this.table, this.objects, this.from, this.to);

  Map<int, GameObject> getObjects(WorldState state) {
    final table = state.getTableOrDefault(this.table);
    final cell = table.getCell(from);
    return Map.fromEntries(
      objects.map((e) {
        final object = cell.objects.elementAtOrNull(e);
        if (object == null) return null;
        return MapEntry(e, object);
      }).nonNulls,
    );
  }
}

@MappableClass()
final class CellHideChanged extends HybridWorldEvent
    with CellHideChangedMappable {
  final GlobalVectorDefinition cell;
  final int? object;
  final bool? hide;

  CellHideChanged(this.cell, {this.object, this.hide});
  CellHideChanged.show(this.cell, {this.object}) : hide = false;
  CellHideChanged.hide(this.cell, {this.object}) : hide = true;

  GameObject? getObject(WorldState state) => object == null
      ? null
      : state
            .getTable(cell.table)
            ?.getCell(cell.position)
            .objects
            .elementAtOrNull(object!);
}

@MappableClass(hook: QuarterTurnsHook())
final class CellRotated extends HybridWorldEvent with CellRotatedMappable {
  final GlobalVectorDefinition cell;

  /// Relative clockwise quarter turns. Negative values turn counterclockwise.
  final int quarterTurns;

  CellRotated(this.cell, {this.quarterTurns = 1});

  bool isValidFor(WorldState state) =>
      state.getTable(cell.table)?.containsCell(cell.position) ?? false;
}

@MappableClass()
final class ObjectIndexChanged extends HybridWorldEvent
    with ObjectIndexChangedMappable {
  final GlobalVectorDefinition cell;
  final int object;
  final int index;

  ObjectIndexChanged(this.cell, this.object, this.index);
  ObjectIndexChanged.fromLocal(
    String table,
    VectorDefinition position,
    this.object,
    this.index,
  ) : cell = GlobalVectorDefinition.fromLocal(table, position);

  GameObject? getObject(WorldState state) => state
      .getTable(cell.table)
      ?.getCell(cell.position)
      .objects
      .elementAtOrNull(object);
}

@MappableClass()
final class TeamChanged extends HybridWorldEvent with TeamChangedMappable {
  final String name;
  final GameTeam team;
  final String? newName;

  TeamChanged(this.name, this.team) : newName = null;
  @MappableConstructor()
  TeamChanged.rename(this.name, this.newName, this.team);
}

@MappableClass()
final class TeamRemoved extends HybridWorldEvent with TeamRemovedMappable {
  final String team;

  TeamRemoved(this.team);
}

@MappableClass()
final class CellMergeStrategyChanged extends HybridWorldEvent
    with CellMergeStrategyChangedMappable {
  final GlobalVectorDefinition cell;
  final LayoutCellMergeStrategy? strategy;
  final int span;

  CellMergeStrategyChanged(this.cell, this.strategy, {this.span = 1});

  bool isValidFor(WorldState state) => state
      .getTableOrDefault(cell.table)
      .canMerge(cell.position, strategy, span);
}

@MappableClass()
final class MetadataChanged extends HybridWorldEvent
    with MetadataChangedMappable {
  final FileMetadata metadata;

  MetadataChanged(this.metadata);
}

@MappableClass()
final class ObjectsRemoved extends HybridWorldEvent
    with ObjectsRemovedMappable {
  final GlobalVectorDefinition cell;
  final List<int>? objects;

  ObjectsRemoved(this.cell, {this.objects});
  ObjectsRemoved.single(this.cell, {int? object})
    : objects = object == null ? null : [object];

  ObjectsRemoved object(int object) => copyWith(objects: [...?objects, object]);

  bool isValidFor(WorldState state) {
    final table = state.getTable(cell.table);
    if (table == null || !table.containsCell(cell.position)) return false;
    final indices = objects;
    if (indices == null) return true;
    final count = table.getCell(cell.position).objects.length;
    return indices.length <= count &&
        indices.every((i) => i >= 0 && i < count) &&
        indices.toSet().length == indices.length;
  }

  Map<int, GameObject>? getObjects(WorldState state) {
    if (objects == null) return null;
    final cellObject = state
        .getTableOrDefault(cell.table)
        .getCell(cell.position);
    return Map.fromEntries(
      objects!.map((e) {
        final object = cellObject.objects.elementAtOrNull(e);
        if (object == null) return null;
        return MapEntry(e, object);
      }).nonNulls,
    );
  }
}

@MappableClass()
final class TableRenamed extends HybridWorldEvent with TableRenamedMappable {
  final String name, newName;

  TableRenamed(this.name, this.newName);
}

@MappableClass()
final class TableRemoved extends HybridWorldEvent with TableRemovedMappable {
  final String name;

  TableRemoved(this.name);
}

@MappableClass()
final class NoteChanged extends HybridWorldEvent with NoteChangedMappable {
  final String name, content;
  final bool? homePage;

  NoteChanged(this.name, this.content, {this.homePage});
}

@MappableClass()
final class NoteRemoved extends HybridWorldEvent with NoteRemovedMappable {
  final String name;

  NoteRemoved(this.name);
}

@MappableClass()
final class WaypointChanged extends HybridWorldEvent
    with WaypointChangedMappable {
  final String? team;
  final Waypoint waypoint;
  final String? name;

  WaypointChanged({this.team, required this.waypoint, this.name});
}

@MappableClass()
final class WaypointRemoved extends HybridWorldEvent
    with WaypointRemovedMappable {
  final String? team;
  final String name;

  WaypointRemoved({this.team, required this.name});
}
