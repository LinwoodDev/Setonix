import 'package:dart_mappable/dart_mappable.dart';

import 'vector.dart';
import 'visual.dart';

part 'definition.mapper.dart';

sealed class GameObjectDefinition {}

@MappableClass(ignoreNull: true)
class FigureDefinition extends GameObjectDefinition
    with FigureDefinitionMappable {
  final FigureBackDefinition back;
  final bool rollable;
  final Map<String, VariationDefinition> variations;
  final FigureStackArt? stackArt;

  FigureDefinition({
    this.variations = const {},
    this.rollable = false,
    required this.back,
    this.stackArt,
  });
}

/// Edges in clockwise order.
@MappableEnum()
enum FigureEdge { top, right, bottom, left }

/// Optional artwork for the visible edge of a partially covered figure.
@MappableClass()
class FigureStackArt with FigureStackArtMappable {
  final String texture;
  final VectorDefinition size;
  final List<FigurePatch> top;
  final List<FigurePatch> right;
  final List<FigurePatch> bottom;
  final List<FigurePatch> left;

  const FigureStackArt({
    required this.texture,
    required this.size,
    this.top = const [],
    this.right = const [],
    this.bottom = const [],
    this.left = const [],
  });

  /// [edge] is the visible board edge after [quarterTurns] clockwise turns.
  /// The returned patches use coordinates of the original, unrotated sprite.
  /// An empty result tells the renderer to use the ordinary face.
  List<FigurePatch> patchesFor(
    VariationDefinition? face, {
    required FigureEdge edge,
    int quarterTurns = 0,
  }) {
    if (face == null ||
        face.texture != texture ||
        face.size != size ||
        size.x <= 0 ||
        size.y <= 0) {
      return const [];
    }
    final sourceEdge = FigureEdge.values[(edge.index - quarterTurns) % 4];
    final patches = switch (sourceEdge) {
      FigureEdge.top => top,
      FigureEdge.right => right,
      FigureEdge.bottom => bottom,
      FigureEdge.left => left,
    };
    for (final patch in patches) {
      if (!_contains(patch.source, patch.sourceSize) ||
          !_contains(patch.offset, patch.size)) {
        return const [];
      }
    }
    return patches;
  }

  // Subtract positive lengths to avoid overflowing on a large offset.
  bool _contains(VectorDefinition offset, VectorDefinition extent) =>
      offset.x >= 0 &&
      offset.y >= 0 &&
      extent.x > 0 &&
      extent.y > 0 &&
      offset.x <= size.x - extent.x &&
      offset.y <= size.y - extent.y;
}

/// Source and destination rectangles in pixels relative to the face sprite.
@MappableClass()
class FigurePatch with FigurePatchMappable {
  final VectorDefinition source;
  final VectorDefinition sourceSize;
  final VectorDefinition offset;
  final VectorDefinition size;

  const FigurePatch({
    required this.source,
    required this.sourceSize,
    required this.offset,
    required this.size,
  });
}

@MappableClass()
class BoardDefinition extends VisualDefinition with BoardDefinitionMappable {
  final VectorDefinition tiles;

  BoardDefinition({
    super.offset,
    super.size,
    required super.texture,
    this.tiles = VectorDefinition.one,
  });
}

@MappableClass()
class VariationDefinition extends VisualDefinition
    with VariationDefinitionMappable {
  final String? category;

  VariationDefinition({
    this.category,
    required super.texture,
    super.offset,
    super.size,
  });
}

@MappableClass()
class FigureBackDefinition extends VisualDefinition
    with FigureBackDefinitionMappable {
  FigureBackDefinition({required super.texture, super.offset, super.size});
}
