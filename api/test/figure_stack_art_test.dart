import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

void main() {
  const texture = 'my-pack/playing-cards.png';
  const size = VectorDefinition(48, 72);
  final face = VariationDefinition(
    texture: texture,
    offset: const VectorDefinition(144, 216),
    size: size,
  );
  const rank = FigurePatch(
    source: VectorDefinition(0, 0),
    sourceSize: VectorDefinition(8, 12),
    offset: VectorDefinition(40, 0),
    size: VectorDefinition(8, 12),
  );
  const suit = FigurePatch(
    source: VectorDefinition(40, 64),
    sourceSize: VectorDefinition(8, 8),
    offset: VectorDefinition(0, 60),
    size: VectorDefinition(12, 12),
  );
  const art = FigureStackArt(
    texture: texture,
    size: size,
    top: [rank],
    right: [rank, suit],
    bottom: [suit, rank],
    left: [suit],
  );

  test('legacy figures omit stack art and missing edges stay empty', () {
    final figure = FigureDefinitionMapper.fromMap({
      'back': {'texture': texture},
    });
    expect(figure.stackArt, isNull);
    expect(figure.toMap(), isNot(contains('stackArt')));
    final empty = FigureStackArtMapper.fromMap({
      'texture': texture,
      'size': [48, 72],
    });
    for (final edge in FigureEdge.values) {
      expect(empty.patchesFor(face, edge: edge), isEmpty);
    }
  });

  test('custom artwork round trips and uses the local sprite coordinates', () {
    final definition = FigureDefinition(
      back: FigureBackDefinition(texture: 'back.png'),
      stackArt: art,
      variations: {'one': face},
    );
    final loaded = FigureDefinitionMapper.fromJson(definition.toJson());
    final sprite = loaded.variations['one'];
    expect(loaded.stackArt, art);
    expect(loaded.stackArt!.patchesFor(sprite, edge: FigureEdge.top), [rank]);
    expect(loaded.stackArt!.patchesFor(sprite, edge: FigureEdge.right), [
      rank,
      suit,
    ]);
    expect(loaded.stackArt!.patchesFor(sprite, edge: FigureEdge.bottom), [
      suit,
      rank,
    ]);
    expect(loaded.stackArt!.patchesFor(sprite, edge: FigureEdge.left), [suit]);
    expect(
      loaded.copyWith(stackArt: null).toMap(),
      isNot(contains('stackArt')),
    );
  });

  test('each exposed board edge selects the original sprite edge', () {
    // Columns are the visible top, right, bottom and left edges of the card.
    final expected = [
      [art.top, art.right, art.bottom, art.left],
      [art.left, art.top, art.right, art.bottom],
      [art.bottom, art.left, art.top, art.right],
      [art.right, art.bottom, art.left, art.top],
    ];
    for (final (turns, row) in expected.indexed) {
      for (final edge in FigureEdge.values) {
        expect(
          art.patchesFor(face, edge: edge, quarterTurns: turns),
          row[edge.index],
          reason: '$edge after $turns clockwise quarter turns',
        );
      }
    }
    expect(
      art.patchesFor(face, edge: FigureEdge.top, quarterTurns: -1),
      art.right,
    );
    expect(
      art.patchesFor(face, edge: FigureEdge.left, quarterTurns: 5),
      art.bottom,
    );
  });

  test('a face must match both the texture and the explicit region size', () {
    for (final other in [
      null,
      face.copyWith(texture: 'different.png'),
      face.copyWith(size: null),
      face.copyWith(size: const VectorDefinition(48, 73)),
      face.copyWith(size: const VectorDefinition(47, 72)),
    ]) {
      expect(art.patchesFor(other, edge: FigureEdge.left), isEmpty);
    }
    for (final invalid in [
      const VectorDefinition(0, 72),
      const VectorDefinition(48, -1),
    ]) {
      expect(
        art
            .copyWith(size: invalid)
            .patchesFor(face.copyWith(size: invalid), edge: FigureEdge.top),
        isEmpty,
      );
    }
  });

  test('one invalid rectangle disables only its own edge', () {
    for (final invalid in [
      rank.copyWith(source: const VectorDefinition(-1, 0)),
      suit.copyWith(source: const VectorDefinition(40, 65)),
      suit.copyWith(sourceSize: const VectorDefinition(9, 8)),
      suit.copyWith(sourceSize: const VectorDefinition(0, 8)),
      rank.copyWith(sourceSize: const VectorDefinition(8, -1)),
      rank.copyWith(offset: const VectorDefinition(0, -1)),
      rank.copyWith(offset: const VectorDefinition(41, 0)),
      suit.copyWith(size: const VectorDefinition(12, 13)),
      suit.copyWith(size: const VectorDefinition(-1, 12)),
      rank.copyWith(size: const VectorDefinition(8, 0)),
    ]) {
      final vertical = art.copyWith(top: [rank, invalid]);
      expect(vertical.patchesFor(face, edge: FigureEdge.top), isEmpty);
      expect(vertical.patchesFor(face, edge: FigureEdge.left), [suit]);
      final fan = art.copyWith(left: [invalid, suit]);
      expect(fan.patchesFor(face, edge: FigureEdge.left), isEmpty);
      expect(fan.patchesFor(face, edge: FigureEdge.top), [rank]);
      expect(
        fan.patchesFor(face, edge: FigureEdge.top, quarterTurns: 1),
        isEmpty,
      );
    }
  });
}
