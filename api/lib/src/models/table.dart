import 'package:dart_mappable/dart_mappable.dart';

import '../helpers/equality.dart';
import 'cell.dart';
import 'vector.dart';

part 'table.mapper.dart';

@MappableClass()
class GameTable with GameTableMappable {
  static const int maxMergeSpan = 1000;
  @MappableField(key: "cells")
  final IgnoreEqualityBox<Map<VectorDefinition, TableCell>> cellsBox;
  final ItemLocation? background;
  final VectorDefinition? minCell, maxCell;

  const GameTable({
    this.cellsBox = const IgnoreEqualityBox({}),
    this.background,
    this.minCell,
    this.maxCell,
  });

  Map<VectorDefinition, TableCell> get cells => cellsBox.content;

  TableCell getCell(VectorDefinition position) =>
      cells[position] ?? TableCell();

  /// Whether this table is limited to the inclusive rectangle between its
  /// configured minimum and maximum cells.
  bool get isRestricted => minCell != null && maxCell != null;

  bool containsCell(VectorDefinition position) =>
      !isRestricted || position.inBounds(minCell!, maxCell!);

  VectorDefinition getParentCell(VectorDefinition position) =>
      switch (cells[position]?.merge) {
        MergedCellStrategy(:final parent) => parent,
        _ => position,
      };

  bool canMerge(
    VectorDefinition anchor,
    LayoutCellMergeStrategy? layout,
    int span,
  ) {
    if (span < 1 || span > maxMergeSpan || !containsCell(anchor)) return false;
    if (cells[anchor]?.merge is MergedCellStrategy) return false;
    if (layout == null) return true;
    for (var i = 1; i < span; i++) {
      final position = layout.cellAt(anchor, i);
      if (!containsCell(position)) return false;
      if (cells[position]?.merge != null && getParentCell(position) != anchor) {
        return false;
      }
    }
    return true;
  }

  /// The upper left corner can differ from the selected cell.
  ({VectorDefinition origin, int span}) mergeBounds(VectorDefinition anchor) {
    final layout = cells[anchor]?.merge;
    if (layout is! LayoutCellMergeStrategy) return (origin: anchor, span: 1);

    var span = 1;
    while (span < maxMergeSpan) {
      final position = layout.cellAt(anchor, span);
      if (!containsCell(position) || getParentCell(position) != anchor) break;
      span++;
    }
    final origin = layout.fromEnd ? layout.cellAt(anchor, span - 1) : anchor;
    return (origin: origin, span: span);
  }

  GameTable withMerge(
    VectorDefinition anchor,
    LayoutCellMergeStrategy? layout,
    int span,
  ) {
    final updated = Map.of(cells);
    final cell = getCell(anchor);
    final old = cell.merge;
    if (old is LayoutCellMergeStrategy) {
      // Resizing hides cells but keeps their stored links.
      for (var i = 1; i < maxMergeSpan; i++) {
        final position = old.cellAt(anchor, i);
        if (getParentCell(position) != anchor) break;
        final released = getCell(position).copyWith(merge: null);
        if (released.isEmpty) {
          updated.remove(position);
        } else {
          updated[position] = released;
        }
      }
    }

    final objects = cell.objects.toList();
    if (layout != null) {
      final link = MergedCellStrategy(anchor);
      for (var i = 1; i < span; i++) {
        final position = layout.cellAt(anchor, i);
        final neighbor = updated[position] ?? TableCell();
        objects.addAll(neighbor.objects);
        updated[position] = neighbor.copyWith(merge: link, objects: []);
      }
    }
    updated[anchor] = cell.copyWith(merge: layout, objects: objects);
    return copyWith.cellsBox(content: updated);
  }
}
