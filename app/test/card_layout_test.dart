import 'package:flutter_test/flutter_test.dart';
import 'package:setonix/board/card_layout.dart';
import 'package:setonix_api/setonix_api.dart' show FigureEdge;

void main() {
  List<double> positions(
    int count, {
    bool fill = false,
    bool reverse = false,
  }) => distributeCardPositions(
    extent: 768,
    cardExtent: 128,
    count: count,
    fillVariableSpace: fill,
    reverse: reverse,
  );

  test('compresses long hands and keeps every card inside the row', () {
    for (final count in [7, 21, 52]) {
      final centers = positions(count);
      expect(centers, hasLength(count));
      expect(centers.first, closeTo(64, 0.00001));
      expect(centers.last, closeTo(704, 0.00001));
      expect(centers, orderedEquals([...centers]..sort()));
    }
  });

  test('reverses both compact and full-width layouts', () {
    for (final fill in [false, true]) {
      expect(
        positions(4, fill: fill, reverse: true),
        positions(4, fill: fill).reversed.toList(),
      );
    }
  });

  test('merged stacks expose the opposite edge when reversed', () {
    for (final reverse in [false, true]) {
      final centers = stackCardPositions(
        extent: 256,
        cardExtent: 128,
        count: 3,
        visiblePercentage: 50,
        reverse: reverse,
      );
      expect(centers, reverse ? [192, 128, 64] : [64, 128, 192]);
      FigureEdge? edge(bool vertical) => exposedCardEdge(
        step: centers[1] - centers.first,
        cardExtent: 128,
        vertical: vertical,
      );
      expect(edge(true), reverse ? FigureEdge.top : FigureEdge.bottom);
      expect(edge(false), reverse ? FigureEdge.left : FigureEdge.right);
    }
    for (final step in [0.0, -128.0, 128.0, 200.0]) {
      expect(
        exposedCardEdge(step: step, cardExtent: 128, vertical: false),
        isNull,
      );
    }
  });
}
