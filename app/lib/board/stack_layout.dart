import 'dart:math' as math;
import 'dart:ui';

import 'package:setonix_api/setonix_api.dart';

/// A stack changes only where cells appear. The hit strip of each card ends
/// at the next card, so taps and drops have exactly one logical destination.
class StackLayout {
  final Rect bounds;
  final Map<VectorDefinition, Rect> strips;
  final StackedCellMergeStrategy strategy;
  final int firstRow, lastRow;
  final Size _size;
  final double? headerDivider;

  StackLayout._({
    required this.bounds,
    required this.strips,
    required this.strategy,
    required this.firstRow,
    required this.lastRow,
    required this._size,
    required this.headerDivider,
  });

  bool get horizontal => strategy.horizontal;

  /// Sprites occupy the whole card even when only their trailing strip is hit.
  Offset cardOrigin(Rect strip) => switch (strategy.startEdge) {
    FigureEdge.bottom => Offset(strip.left, strip.bottom - _size.height),
    FigureEdge.right => Offset(strip.right - _size.width, strip.top),
    _ => strip.topLeft,
  };

  static const backStep = 0.16;
  static const fanStep = 0.5;
  static const gap = 0.14;

  static StackLayout? build(
    GameTable table,
    StackedCellMergeStrategy? strategy,
    Size size, {
    Size? viewport,
  }) {
    final min = table.minCell;
    final max = table.maxCell;
    if (strategy == null || min == null || max == null) return null;
    final firstRow = strategy.firstRow ?? min.y;
    final lastRow = strategy.lastRow ?? max.y;
    if (min.x > max.x ||
        max.x - min.x >= GameTable.maxMergeSpan ||
        firstRow < min.y ||
        lastRow > max.y ||
        firstRow > lastRow) {
      return null;
    }
    final spacing = strategy.spacing;
    final percentage = strategy.visiblePercentage;
    if (spacing == null && (percentage < 1 || percentage > 100)) return null;
    final stepX = spacing?.x ?? 1.0;
    if (!stepX.isFinite ||
        stepX <= 0 ||
        (spacing != null && (!spacing.y.isFinite || spacing.y <= 0))) {
      return null;
    }
    // Work in card units. Across is the pile index, along is the order
    // within a pile. Orient every slot together, including stock and waste.
    double left(int x) => min.x + (x - min.x) * stepX;
    final strips = <VectorDefinition, Rect>{};
    final groups = <int, List<VectorDefinition>>{};
    final outside = <VectorDefinition>[];
    for (final entry in table.cells.entries) {
      final cell = entry.key;
      if (!table.containsCell(cell) || entry.value.objects.isEmpty) continue;
      if (cell.y >= firstRow && cell.y <= lastRow) {
        final group = spacing == null ? cell.x : cell.y;
        (groups[group] ??= []).add(cell);
      } else {
        outside.add(cell);
      }
    }

    final top = firstRow + (firstRow == min.y ? 0.0 : gap);
    var bottom = top + 1;
    if (spacing != null) {
      // Staggered rows keep their original slots even as cards disappear.
      // Only a neighbour in the next row can cover a card's lower portion.
      bottom += (lastRow - firstRow) * spacing.y;
      for (final row in groups.entries) {
        final y = top + (row.key - firstRow) * spacing.y;
        final below = groups[row.key + 1] ?? const <VectorDefinition>[];
        for (final card in row.value) {
          final covered =
              spacing.y < 1 &&
              below.any((other) => (other.x - card.x).abs() * stepX < 1);
          strips[card] = Rect.fromLTWH(
            left(card.x),
            y,
            1,
            covered ? spacing.y : 1,
          );
        }
      }
    } else {
      final faceStep = percentage / 100;
      // Leave room for ordinary deals, then grow the board without changing
      // the pack's overlap or stretching the exposed artwork.
      if (viewport != null && !viewport.isEmpty) {
        final columns = max.x - min.x + 1;
        final aspect = viewport.aspectRatio * size.height / size.width;
        final length = strategy.horizontal
            ? columns * aspect
            : columns / aspect;
        final footer = max.y > lastRow ? max.y - lastRow + gap : 0.0;
        final available = length - (top - min.y) - footer - 1;
        final maximum = (lastRow - firstRow) * math.max(faceStep, backStep);
        bottom += math.min(maximum, math.max(columns * faceStep, available));
      }
      for (var x = min.x; x <= max.x; x++) {
        final cards = groups[x] ?? [VectorDefinition(x, firstRow)];
        cards.sort((a, b) => a.y.compareTo(b.y));
        var y = top;
        for (final card in cards) {
          final height = card == cards.last
              ? 1.0
              : table.cells[card]!.objects.first.hidden
              ? backStep
              : faceStep;
          strips[card] = Rect.fromLTWH(x.toDouble(), y, 1, height);
          y += height;
        }
        bottom = math.max(bottom, y);
      }
    }
    // Keep header and footer slots accessible even if a target is empty.
    // The waste fan occupies the next blank slot across the board.
    final footer = bottom + gap;
    final covered = <VectorDefinition>{};
    final stride = (1 / stepX).clamp(1, GameTable.maxMergeSpan).ceil();
    for (final cell in outside) {
      final count = table.cells[cell]!.objects.length;
      final offset = (count - 1) * fanStep;
      final y = cell.y < firstRow
          ? cell.y.toDouble()
          : footer + (cell.y - lastRow - 1);
      strips[cell] = Rect.fromLTWH(left(cell.x) + offset, y, 1, 1);
      if (offset > 0) covered.add(VectorDefinition(cell.x + stride, cell.y));
    }
    // Fractional column steps stagger the tableau. Empty slots outside it
    // must stay a whole card apart so they don't intercept a neighbour's tap.
    for (final y in {firstRow - 1, lastRow + 1}) {
      if (y < min.y || y > max.y) continue;
      for (var x = min.x; x <= max.x; x += stride) {
        final cell = VectorDefinition(x, y);
        if (covered.contains(cell)) continue;
        if (stride > 1 &&
            outside.any((c) => c.y == y && (c.x - x).abs() < stride)) {
          continue;
        }
        strips[cell] ??= Rect.fromLTWH(
          left(x),
          y < firstRow ? y.toDouble() : footer,
          1,
          1,
        );
      }
    }
    final end = max.y > lastRow ? footer + max.y - lastRow : bottom;
    final horizontal = strategy.horizontal;
    final fromEnd = strategy.fromEnd;
    double along(double y) => fromEnd ? end - y : y - min.y;
    Rect orient(Rect slot) {
      final across = slot.left - min.x;
      final start = along(fromEnd ? slot.bottom : slot.top);
      return Rect.fromLTWH(
        (min.x + (horizontal ? start : across)) * size.width,
        (min.y + (horizontal ? across : start)) * size.height,
        (horizontal ? slot.height : slot.width) * size.width,
        (horizontal ? slot.width : slot.height) * size.height,
      );
    }

    final divider = along(firstRow + gap / 2);
    return StackLayout._(
      bounds: orient(
        Rect.fromLTRB(min.x.toDouble(), min.y.toDouble(), left(max.x) + 1, end),
      ),
      strips: strips.map((cell, slot) => MapEntry(cell, orient(slot))),
      strategy: strategy,
      firstRow: firstRow,
      lastRow: lastRow,
      size: size,
      headerDivider: firstRow == min.y
          ? null
          : horizontal
          ? (min.x + divider) * size.width
          : (min.y + divider) * size.height,
    );
  }
}
