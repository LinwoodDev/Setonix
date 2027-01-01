import 'package:dart_mappable/dart_mappable.dart';

import 'definition.dart';
import 'vector.dart';

part 'cell.mapper.dart';

@MappableClass(hook: QuarterTurnsHook())
class TableCell with TableCellMappable {
  final List<GameObject> objects;
  final List<BoardTile> tiles;
  final CellMergeStrategy? merge;

  /// Clockwise quarter turns at this position, independent of its contents.
  final int quarterTurns;

  TableCell({
    this.objects = const [],
    this.tiles = const [],
    this.merge,
    this.quarterTurns = 0,
  }) {
    RangeError.checkValueInInterval(quarterTurns, 0, 3, 'quarterTurns');
  }

  bool get isEmpty =>
      objects.isEmpty && tiles.isEmpty && merge == null && quarterTurns == 0;
}

// dart_mappable normally rounds fractional JSON values when decoding ints.
final class QuarterTurnsHook extends MappingHook {
  const QuarterTurnsHook();

  @override
  Object? beforeDecode(Object? value) {
    if (value is Map &&
        value.containsKey('quarterTurns') &&
        value['quarterTurns'] is! int) {
      throw const FormatException('quarterTurns must be an integer');
    }
    return value;
  }
}

@MappableClass()
class GameObject with GameObjectMappable {
  final ItemLocation asset;
  final String? variation;
  final bool hidden;

  GameObject(this.asset, {this.variation, this.hidden = false});
}

@MappableClass()
class BoardTile with BoardTileMappable {
  final ItemLocation asset;
  final VectorDefinition tile;

  BoardTile(this.asset, this.tile);
}

@MappableEnum()
enum CellMergeDirection { horizontal, vertical }

@MappableClass(discriminatorKey: 'type')
sealed class CellMergeStrategy with CellMergeStrategyMappable {
  const CellMergeStrategy();
}

/// A covered cell always points directly to its selectable parent.
@MappableClass()
final class MergedCellStrategy extends CellMergeStrategy
    with MergedCellStrategyMappable {
  final VectorDefinition parent;

  const MergedCellStrategy(this.parent);
}

@MappableClass(discriminatorKey: 'type')
sealed class LayoutCellMergeStrategy extends CellMergeStrategy
    with LayoutCellMergeStrategyMappable {
  const LayoutCellMergeStrategy();

  FigureEdge get startEdge;

  bool get horizontal =>
      startEdge == FigureEdge.left || startEdge == FigureEdge.right;

  bool get fromEnd =>
      startEdge == FigureEdge.bottom || startEdge == FigureEdge.right;

  /// Index zero is always the cell the player selected.
  VectorDefinition cellAt(VectorDefinition anchor, int index) {
    final offset = fromEnd ? -index : index;
    return horizontal
        ? VectorDefinition(anchor.x + offset, anchor.y)
        : VectorDefinition(anchor.x, anchor.y + offset);
  }
}

@MappableClass(ignoreNull: true)
final class StackedCellMergeStrategy extends LayoutCellMergeStrategy
    with StackedCellMergeStrategyMappable {
  @override
  final FigureEdge startEdge;
  final int visiblePercentage;

  /// In a scripted board view these rows overlap without combining objects.
  /// Omitted endpoints use the table bounds.
  final int? firstRow, lastRow;
  final CellSpacing? spacing;

  const StackedCellMergeStrategy({
    this.startEdge = FigureEdge.top,
    this.visiblePercentage = 10,
    this.firstRow,
    this.lastRow,
    this.spacing,
  });
}

/// Fixed distances across and along the piles, measured in cell units.
@MappableClass()
final class CellSpacing with CellSpacingMappable {
  final double x, y;

  const CellSpacing({required this.x, required this.y});
}

@MappableClass()
final class DistributeCellMergeStrategy extends LayoutCellMergeStrategy
    with DistributeCellMergeStrategyMappable {
  final int maxCards;
  final bool fillVariableSpace;
  final bool reverse;
  final CellMergeDirection direction;

  const DistributeCellMergeStrategy({
    this.maxCards = 5,
    this.fillVariableSpace = true,
    this.reverse = false,
    this.direction = CellMergeDirection.horizontal,
  });

  // Reversing a hand only changes the order within its reserved area.
  @override
  FigureEdge get startEdge => direction == CellMergeDirection.horizontal
      ? FigureEdge.left
      : FigureEdge.top;
}
