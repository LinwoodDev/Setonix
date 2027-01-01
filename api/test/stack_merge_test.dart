import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

final class _Assets extends AssetManager {
  @override
  Iterable<MapEntry<String, SetonixData>> get packs => const [];

  @override
  SetonixData? getPack(String key) => null;

  @override
  bool hasPack(String key) => false;
}

WorldState _apply(WorldState state, ServerWorldEvent event) =>
    processServerEvent(event, state, signature: const []).state!;

GameTable _reload(WorldState state) =>
    SetonixData.fromData(state.save().exportAsBytes()).getTable()!;

void main() {
  test('unmerging releases cells outside the resized table', () {
    const origin = VectorDefinition.zero, end = VectorDefinition(2, 0);
    var state = WorldState(
      data: SetonixData.empty(),
      table: const GameTable(minCell: origin, maxCell: end),
    );
    state = _apply(
      state,
      CellMergeStrategyChanged(
        state.toGlobal(origin),
        const StackedCellMergeStrategy(startEdge: FigureEdge.left),
        span: 3,
      ),
    );
    expect(state.table.getParentCell(end), origin);
    state = _apply(
      state,
      TableBoundsChanged(
        '',
        minCell: origin,
        maxCell: const VectorDefinition(1, 0),
      ),
    );
    state = _apply(
      state,
      CellMergeStrategyChanged(state.toGlobal(origin), null),
    );
    state = _apply(
      state,
      TableBoundsChanged('', minCell: origin, maxCell: end),
    );
    expect(state.table.getParentCell(end), end);
  });

  const center = VectorDefinition.one;
  const north = VectorDefinition(1, 0);
  const east = VectorDefinition(2, 1);
  const south = VectorDefinition(1, 2);
  const west = VectorDefinition(0, 1);
  const board = GameTable(
    minCell: VectorDefinition.zero,
    maxCell: VectorDefinition(2, 2),
  );
  final assets = _Assets();
  final cards = [
    for (final name in ['first', 'second', 'third'])
      GameObject(ItemLocation('test', 'cards'), variation: name),
  ];

  for (final (edge, anchor, end, origin) in const [
    (FigureEdge.top, north, south, north),
    (FigureEdge.right, east, west, west),
    (FigureEdge.bottom, south, north, north),
    (FigureEdge.left, west, east, west),
  ]) {
    final layout = StackedCellMergeStrategy(
      startEdge: edge,
      visiblePercentage: 31,
    );

    test('stack events preserve the ${edge.name} edge and spacing', () {
      expect(layout.horizontal, anchor.y == end.y);
      expect(layout.fromEnd, anchor != origin);
      expect(layout.toMap(), {
        'type': 'StackedCellMergeStrategy',
        'startEdge': edge.name,
        'visiblePercentage': 31,
      });
      final change = CellMergeStrategyChanged(
        GlobalVectorDefinition.fromLocal('', anchor),
        layout,
        span: 3,
      );
      expect(WorldEventMapper.fromJson(encodeNetworkEvent(change)), change);
    });

    test(
      'stack from ${edge.name} absorbs cards in order and retains the anchor',
      () {
        final path = [anchor, center, end];
        final state = WorldState(
          data: SetonixData.empty(),
          table: board.copyWith.cellsBox(
            content: {
              for (final (i, position) in path.indexed)
                position: TableCell(objects: [cards[i]]),
            },
          ),
        );
        final event = CellMergeStrategyChanged(
          state.toGlobal(anchor),
          layout,
          span: 3,
        );
        expect(
          isValidClientEvent(event, 2, state, assetManager: assets),
          isTrue,
        );
        final merged = _apply(state, event);
        for (final table in [merged.table, _reload(merged)]) {
          expect(table.getCell(anchor).merge, layout);
          expect(table.getCell(anchor).objects, cards);
          expect(table.getParentCell(anchor), anchor);
          expect(table.mergeBounds(anchor), (origin: origin, span: 3));
          for (final position in [center, end]) {
            final cell = table.getCell(position);
            expect(cell.objects, isEmpty);
            expect(cell.merge, MergedCellStrategy(anchor));
            expect(table.getParentCell(position), anchor);
          }
        }
        for (final invalid in [
          CellMergeStrategyChanged(state.toGlobal(end), layout, span: 2),
          CellMergeStrategyChanged(state.toGlobal(anchor), layout, span: 4),
        ]) {
          expect(
            isValidClientEvent(invalid, 2, state, assetManager: assets),
            isFalse,
          );
          expect(
            processServerEvent(invalid, state, signature: const []).state,
            isNull,
          );
        }
      },
    );
  }

  test(
    'changing side or axis releases old neighbors and keeps cell content',
    () {
      final tile = BoardTile(ItemLocation('test', 'board'), center);
      var state = WorldState(
        data: SetonixData.empty(),
        table: board.copyWith.cellsBox(
          content: {
            center: TableCell(objects: [cards.first]),
            west: TableCell(objects: [cards[1]], quarterTurns: 1),
            east: TableCell(objects: [cards.last], tiles: [tile]),
          },
        ),
      );
      void change(FigureEdge? edge) {
        state = _apply(
          state,
          CellMergeStrategyChanged(
            state.toGlobal(center),
            edge == null ? null : StackedCellMergeStrategy(startEdge: edge),
            span: edge == null ? 1 : 2,
          ),
        );
      }

      change(FigureEdge.right);
      expect(state.table.getParentCell(west), center);
      change(FigureEdge.left);
      expect(state.table.getCell(west), TableCell(quarterTurns: 1));
      expect(state.table.getParentCell(east), center);
      expect(state.table.mergeBounds(center), (origin: center, span: 2));
      change(FigureEdge.bottom);
      expect(state.table.getCell(east), TableCell(tiles: [tile]));
      expect(state.table.getParentCell(north), center);
      expect(state.table.mergeBounds(center), (origin: north, span: 2));
      change(null);
      expect(state.table.cells.containsKey(north), isFalse);
      expect(state.table.getParentCell(north), north);
      expect(state.table.mergeBounds(center), (origin: center, span: 1));
      expect(state.table.getCell(center), TableCell(objects: cards));
    },
  );

  test('a second stack cannot claim or detach another stack’s neighbor', () {
    final initial = WorldState(data: SetonixData.empty(), table: board);
    const left = StackedCellMergeStrategy(startEdge: FigureEdge.left);
    const right = StackedCellMergeStrategy(startEdge: FigureEdge.right);
    final state = _apply(
      initial,
      CellMergeStrategyChanged(initial.toGlobal(west), left, span: 2),
    );
    for (final event in [
      CellMergeStrategyChanged(state.toGlobal(east), right, span: 2),
      CellMergeStrategyChanged(state.toGlobal(center), null),
      CellMergeStrategyChanged(state.toGlobal(center), right, span: 2),
    ]) {
      expect(
        isValidClientEvent(event, 2, state, assetManager: assets),
        isFalse,
      );
      expect(isValidServerEvent(event, state), isFalse);
    }
    final expanded = _apply(
      state,
      CellMergeStrategyChanged(state.toGlobal(west), left, span: 3),
    );
    expect(expanded.table.getParentCell(east), west);
  });

  test('a distributed row links each cell to its anchor', () {
    final state = WorldState(data: SetonixData.empty(), table: board);
    const layout = DistributeCellMergeStrategy();
    final merged = _apply(
      state,
      CellMergeStrategyChanged(state.toGlobal(west), layout, span: 3),
    );
    final table = _reload(merged);
    expect(table.getCell(west).merge, layout);
    expect(table.getParentCell(east), west);
    expect(table.mergeBounds(west), (origin: west, span: 3));
  });

  test('invalid start edges are rejected when decoding stack layouts', () {
    expect(
      () => CellMergeStrategyMapper.fromMap({
        'type': 'StackedCellMergeStrategy',
        'startEdge': 'diagonal',
      }),
      throwsA(isA<Exception>()),
    );
  });
}
