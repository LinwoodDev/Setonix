import 'package:dart_mappable/dart_mappable.dart';

import 'cell.dart';
import 'table.dart';
import 'vector.dart';

part "toolbar.mapper.dart";

@MappableClass()
final class GameToolbar with GameToolbarMappable {
  final bool editable;
  final List<ToolbarAction> actions;
  final BoardHints? boardHints;

  const GameToolbar({
    this.editable = true,
    this.actions = const [],
    this.boardHints,
  });
}

/// Per-player data for one table. Marker names refer to styles in the pack.
@MappableClass(ignoreNull: true)
final class BoardHints with BoardHintsMappable {
  final String table;
  final List<String> names;

  /// Optional private projection for this recipient. The shared table stays
  /// authoritative for snapshots, saves and validating move origins.
  final GameTable? view;

  /// Consecutive rows to overlap visually. Each card keeps its own address
  /// for input, legal moves, save files and network validation.
  final StackedCellMergeStrategy? stacks;

  /// Each row starts with source x, y and object index, followed by target
  /// triples (x, y, marker index). Null allows free play, [] locks all moves.
  final List<List<int>>? moves;
  final List<int> markers;

  const BoardHints({
    this.table = '',
    this.names = const [],
    this.view,
    this.stacks,
    this.moves,
    this.markers = const [],
  });

  List<int>? _row(VectorDefinition from, int index) {
    final rows = moves;
    if (rows == null) return null;
    for (final row in rows) {
      if (row.length >= 6 &&
          row[0] == from.x &&
          row[1] == from.y &&
          row[2] == index) {
        return row;
      }
    }
    return null;
  }

  bool canDrag(VectorDefinition from, int index) =>
      moves == null || _row(from, index) != null;

  String? _at(List<int> data, int start, VectorDefinition cell) {
    for (var i = start; i + 2 < data.length; i += 3) {
      if (data[i] == cell.x && data[i + 1] == cell.y) {
        final id = data[i + 2];
        if (id >= 0 && id < names.length) return names[id];
      }
    }
    return null;
  }

  String? target(VectorDefinition from, int index, VectorDefinition to) {
    final row = _row(from, index);
    return row == null ? null : _at(row, 3, to);
  }

  String? markerAt(VectorDefinition cell) => _at(markers, 0, cell);
}

@MappableClass()
final class ToolbarAction with ToolbarActionMappable {
  final String id;
  final String label;
  final bool enabled;
  final bool showInToolbar;

  const ToolbarAction({
    required this.id,
    required this.label,
    this.enabled = true,
    this.showInToolbar = true,
  });
}
