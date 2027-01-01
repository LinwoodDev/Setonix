import 'dart:convert';

import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

void main() {
  test('board hints and cell layouts use the same stack defaults', () {
    final hints = BoardHintsMapper.fromJson(
      '{"stacks":{"type":"StackedCellMergeStrategy"}}',
    );
    expect(hints.stacks, const StackedCellMergeStrategy());
    expect(BoardHintsMapper.fromJson('{}').stacks, isNull);
  });

  for (final edge in FigureEdge.values) {
    test('a stack starting at ${edge.name} preserves board coordinates', () {
      const source = VectorDefinition(1, 7);
      const destination = VectorDefinition(3, 5);
      final stacks = StackedCellMergeStrategy(
        firstRow: 2,
        lastRow: 9,
        startEdge: edge,
        visiblePercentage: 37,
        spacing: const CellSpacing(x: 0.25, y: 0.75),
      );
      final toolbar = GameToolbar(
        boardHints: BoardHints(
          stacks: stacks,
          names: const ['move'],
          markers: const [1, 7, 0],
          moves: const [
            [1, 7, 0, 3, 5, 0],
          ],
        ),
      );
      final wire = toolbar.toJson();
      final data = jsonDecode(wire)['boardHints']['stacks'] as Map;
      expect(data, stacks.toMap());
      final hints = GameToolbarMapper.fromJson(wire).boardHints!;
      expect(hints.stacks, stacks);
      expect(hints.markerAt(source), 'move');
      expect(hints.target(source, 0, destination), 'move');
    });
  }
}
