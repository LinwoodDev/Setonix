import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:setonix/board/stack_layout.dart';
import 'package:setonix_api/setonix_api.dart';

const _pyramid = StackedCellMergeStrategy(
  lastRow: 6,
  spacing: CellSpacing(x: 0.5, y: 0.46),
);
const _size = Size(100, 100);
const _stock = VectorDefinition(4, 7);
const _waste = VectorDefinition(8, 7);

GameTable _table(
  Iterable<VectorDefinition> cards, {
  VectorDefinition hidden = _stock,
}) =>
    const GameTable(
      minCell: VectorDefinition.zero,
      maxCell: VectorDefinition(12, 7),
    ).copyWith.cellsBox(
      content: {
        for (final card in cards)
          card: TableCell(
            objects: [
              GameObject(ItemLocation('core', 'cards'), hidden: card == hidden),
            ],
          ),
      },
    );

StackLayout _layout(Iterable<VectorDefinition> cards) =>
    StackLayout.build(_table(cards), _pyramid, _size)!;

void _expectCard(
  StackLayout layout,
  VectorDefinition cell,
  Rect hit, {
  Offset? origin,
}) {
  final strip = layout.strips[cell]!;
  expect(strip, rectMoreOrLessEquals(hit), reason: 'Hit area at $cell');
  expect(
    layout.cardOrigin(strip),
    offsetMoreOrLessEquals(origin ?? hit.topLeft),
    reason: 'Full card at $cell',
  );
}

void main() {
  test('Pyramid staggers seven rows over a stationary stock and waste', () {
    final layout = _layout([
      for (var y = 0; y < 7; y++)
        for (var i = 0; i <= y; i++) VectorDefinition(6 - y + 2 * i, y),
      _stock,
    ]);
    final strips = layout.strips;
    expect(layout.bounds.width, 700);
    expect(layout.bounds.height, closeTo(490, 0.001));
    expect(strips[const VectorDefinition(6, 0)]!.center.dx, 350);
    expect(strips[const VectorDefinition(5, 1)]!.left, 250);
    expect(strips[const VectorDefinition(7, 1)]!.left, 350);
    final base = strips[const VectorDefinition(12, 6)]!;
    expect(base.height, 100);
    expect(base.right, layout.bounds.right);
    expect(strips[_stock]!.top - base.bottom, closeTo(14, 0.001));
    expect(strips[_stock]!.left, 200);
    expect(strips[_waste]!.left, 400);
    for (final slot in [_stock, _waste]) {
      final rect = strips[slot]!;
      expect(strips.values.where(rect.overlaps), [rect]);
      expect(rect.bottom, closeTo(layout.bounds.bottom, 0.001));
    }

    final cleared = _layout([_waste]);
    expect(cleared.bounds, layout.bounds);
    expect(cleared.strips[_stock], strips[_stock]);
    expect(cleared.strips[_waste], strips[_waste]);
  });

  test('only an immediate overlapping child shortens the exposed strip', () {
    const top = VectorDefinition(6, 0);
    const left = VectorDefinition(5, 1);
    const right = VectorDefinition(7, 1);
    const lower = VectorDefinition(6, 2);
    final both = _layout([top, left, right, lower]).strips;
    expect(both[top]!.height, closeTo(46, 0.001));
    for (final last in [left, right]) {
      final one = _layout([top, last, lower]).strips;
      expect(one[top], both[top]);
      expect(one[last], both[last]);
      expect(one[lower]!.top, closeTo(92, 0.001));
    }
    final free = _layout([top, lower, const VectorDefinition(8, 1)]).strips;
    expect(free, isNot(contains(left)));
    expect(free, isNot(contains(right)));
    expect(free[top]!.topLeft, both[top]!.topLeft);
    expect(free[top]!.height, 100);
    expect(free[lower], both[lower]);
  });

  test('ordinary stacks still close gaps and reserve empty column targets', () {
    const first = VectorDefinition(2, 1);
    const last = VectorDefinition(2, 6);
    final layout = StackLayout.build(
      _table([last, first]),
      const StackedCellMergeStrategy(
        firstRow: 1,
        lastRow: 6,
        visiblePercentage: 46,
      ),
      _size,
    )!;
    expect(layout.bounds.width, 1300);
    expect(layout.strips[first]!.left, 200);
    expect(layout.strips[first]!.height, closeTo(46, 0.001));
    expect(
      layout.strips[first]!.bottom,
      closeTo(layout.strips[last]!.top, 0.001),
    );
    expect(
      layout.strips[const VectorDefinition(0, 1)]!.height,
      closeTo(100, 0.001),
    );
  });

  group('stack directions with 100 × 150 cards', () {
    const size = Size(100, 150);
    const header = VectorDefinition(0, 2);
    const back = VectorDefinition(-1, 3);
    const middle = VectorDefinition(-1, 5);
    const last = VectorDefinition(-1, 8);
    const shorter = VectorDefinition(0, 7);
    const empty = VectorDefinition(1, 3);
    final table =
        _table([
          header,
          back,
          middle,
          last,
          const VectorDefinition(0, 4),
          shorter,
        ], hidden: back).copyWith(
          minCell: const VectorDefinition(-1, 2),
          maxCell: const VectorDefinition(1, 8),
        );

    StackLayout build(FigureEdge edge, {int visiblePercentage = 46}) =>
        StackLayout.build(
          table,
          StackedCellMergeStrategy(
            firstRow: 3,
            startEdge: edge,
            visiblePercentage: visiblePercentage,
          ),
          size,
        )!;

    test('omitted limits use each table edge and the default exposes 10%', () {
      const strategy = StackedCellMergeStrategy();
      final all = StackLayout.build(table, strategy, size)!;
      expect(all.strategy, same(strategy));
      expect((all.firstRow, all.lastRow), (2, 8));
      expect(all.headerDivider, isNull);
      expect(all.horizontal, isFalse);
      _expectCard(all, header, const Rect.fromLTWH(0, 300, 100, 15));

      final afterHeader = build(FigureEdge.right);
      expect((afterHeader.firstRow, afterHeader.lastRow), (3, 8));
      expect(afterHeader.horizontal, isTrue);
      final beforeFooter = StackLayout.build(
        table,
        const StackedCellMergeStrategy(lastRow: 7),
        size,
      )!;
      expect((beforeFooter.firstRow, beforeFooter.lastRow), (2, 7));
      expect(
        beforeFooter.strips[last]!.bottom,
        closeTo(beforeFooter.bounds.bottom, 0.001),
      );
    });

    test('reversed and out-of-bounds row limits fall back to the grid', () {
      for (final strategy in const [
        StackedCellMergeStrategy(firstRow: 1),
        StackedCellMergeStrategy(lastRow: 9),
        StackedCellMergeStrategy(firstRow: 5, lastRow: 4),
      ]) {
        expect(StackLayout.build(table, strategy, size), isNull);
      }
    });

    test('only covered faces use the configured compact percentage', () {
      final layout = build(FigureEdge.top, visiblePercentage: 30);
      expect(
        layout.bounds,
        rectMoreOrLessEquals(const Rect.fromLTWH(-100, 300, 300, 390)),
      );
      _expectCard(layout, back, const Rect.fromLTWH(-100, 471, 100, 24));
      _expectCard(layout, middle, const Rect.fromLTWH(-100, 495, 100, 45));
      _expectCard(layout, last, const Rect.fromLTWH(-100, 540, 100, 150));
      _expectCard(layout, shorter, const Rect.fromLTWH(0, 516, 100, 150));
    });

    test('top and bottom mirror the header and both compressed stacks', () {
      final top = build(FigureEdge.top);
      final bottom = build(FigureEdge.bottom);
      const bounds = Rect.fromLTWH(-100, 300, 300, 414);
      expect(top.bounds, rectMoreOrLessEquals(bounds));
      expect(bottom.bounds, rectMoreOrLessEquals(bounds));
      expect(top.headerDivider, closeTo(460.5, 0.001));
      expect(bottom.headerDivider, closeTo(553.5, 0.001));
      _expectCard(top, header, const Rect.fromLTWH(0, 300, 100, 150));
      _expectCard(top, back, const Rect.fromLTWH(-100, 471, 100, 24));
      _expectCard(top, middle, const Rect.fromLTWH(-100, 495, 100, 69));
      _expectCard(top, last, const Rect.fromLTWH(-100, 564, 100, 150));
      _expectCard(top, shorter, const Rect.fromLTWH(0, 540, 100, 150));
      _expectCard(bottom, header, const Rect.fromLTWH(0, 564, 100, 150));
      _expectCard(
        bottom,
        back,
        const Rect.fromLTWH(-100, 519, 100, 24),
        origin: const Offset(-100, 393),
      );
      _expectCard(
        bottom,
        middle,
        const Rect.fromLTWH(-100, 450, 100, 69),
        origin: const Offset(-100, 369),
      );
      _expectCard(bottom, last, const Rect.fromLTWH(-100, 300, 100, 150));
      _expectCard(bottom, shorter, const Rect.fromLTWH(0, 324, 100, 150));
      _expectCard(bottom, empty, const Rect.fromLTWH(100, 393, 100, 150));
    });

    test('left and right transpose cells while keeping the table anchor', () {
      final left = build(FigureEdge.left);
      final right = build(FigureEdge.right);
      const bounds = Rect.fromLTWH(-100, 300, 276, 450);
      expect(left.bounds, rectMoreOrLessEquals(bounds));
      expect(right.bounds, rectMoreOrLessEquals(bounds));
      expect(left.headerDivider, closeTo(7, 0.001));
      expect(right.headerDivider, closeTo(69, 0.001));
      _expectCard(left, header, const Rect.fromLTWH(-100, 450, 100, 150));
      _expectCard(left, back, const Rect.fromLTWH(14, 300, 16, 150));
      _expectCard(left, middle, const Rect.fromLTWH(30, 300, 46, 150));
      _expectCard(left, last, const Rect.fromLTWH(76, 300, 100, 150));
      _expectCard(left, shorter, const Rect.fromLTWH(60, 450, 100, 150));
      _expectCard(left, empty, const Rect.fromLTWH(14, 600, 100, 150));
      _expectCard(right, header, const Rect.fromLTWH(76, 450, 100, 150));
      _expectCard(
        right,
        back,
        const Rect.fromLTWH(46, 300, 16, 150),
        origin: const Offset(-38, 300),
      );
      _expectCard(
        right,
        middle,
        const Rect.fromLTWH(0, 300, 46, 150),
        origin: const Offset(-54, 300),
      );
      _expectCard(right, last, const Rect.fromLTWH(-100, 300, 100, 150));
      _expectCard(right, shorter, const Rect.fromLTWH(-84, 450, 100, 150));
      _expectCard(right, empty, const Rect.fromLTWH(-38, 600, 100, 150));
    });

    test(
      'a fixed right stack keeps gaps and places the footer on the left',
      () {
        const peak = VectorDefinition(6, 0);
        const child = VectorDefinition(5, 1);
        final strategy = _pyramid.copyWith(
          startEdge: FigureEdge.right,
          visiblePercentage: 30,
        );
        final layout = StackLayout.build(
          _table([peak, child, _stock]),
          strategy,
          size,
        )!;
        expect(
          layout.bounds,
          rectMoreOrLessEquals(const Rect.fromLTWH(0, 0, 490, 1050)),
        );
        expect(layout.headerDivider, isNull);
        _expectCard(
          layout,
          peak,
          const Rect.fromLTWH(444, 450, 46, 150),
          origin: const Offset(390, 450),
        );
        _expectCard(layout, child, const Rect.fromLTWH(344, 375, 100, 150));
        _expectCard(layout, _stock, const Rect.fromLTWH(0, 300, 100, 150));
        _expectCard(layout, _waste, const Rect.fromLTWH(0, 600, 100, 150));

        final freed = StackLayout.build(
          _table([peak, _stock]),
          strategy,
          size,
        )!;
        expect(freed.bounds, layout.bounds);
        _expectCard(freed, peak, const Rect.fromLTWH(390, 450, 100, 150));
        expect(freed.strips[_stock], layout.strips[_stock]);
      },
    );
  });

  test('compact percentages outside 1–100 fall back to the grid', () {
    for (final percentage in [-1, 0, 101]) {
      final strategy = StackedCellMergeStrategy(visiblePercentage: percentage);
      expect(StackLayout.build(_table([]), strategy, _size), isNull);
    }
  });

  test('invalid fixed steps fall back to the grid', () {
    for (final step in [0.0, -0.5, double.nan, double.infinity]) {
      for (final spacing in [
        CellSpacing(x: step, y: 0.46),
        CellSpacing(x: 0.5, y: step),
      ]) {
        expect(
          StackLayout.build(
            _table([]),
            StackedCellMergeStrategy(spacing: spacing),
            _size,
          ),
          isNull,
        );
      }
    }
  });
}
