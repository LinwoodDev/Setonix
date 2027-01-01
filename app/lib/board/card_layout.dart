import 'dart:math' as math;

import 'package:setonix_api/setonix_api.dart' show FigureEdge;

/// Object zero is on top. Reversing the stack moves that card to the far
/// end and exposes the opposite edge of the cards behind it.
List<double> stackCardPositions({
  required double extent,
  required double cardExtent,
  required int count,
  required int visiblePercentage,
  required bool reverse,
}) {
  final step = cardExtent * (visiblePercentage / 100);
  return List.generate(count, (i) {
    final center = cardExtent / 2 + i * step;
    return reverse ? extent - center : center;
  });
}

/// [step] is the distance from the card on top to the one behind it.
FigureEdge? exposedCardEdge({
  required double step,
  required double cardExtent,
  required bool vertical,
}) {
  if (step == 0 || step.abs() >= cardExtent) return null;
  if (vertical) return step > 0 ? FigureEdge.bottom : FigureEdge.top;
  return step > 0 ? FigureEdge.right : FigureEdge.left;
}

/// Places cards within a merged cell, keeping a compact hand at most one
/// card-width apart and compressing it only when it no longer fits.
List<double> distributeCardPositions({
  required double extent,
  required double cardExtent,
  required int count,
  required bool fillVariableSpace,
  required bool reverse,
}) {
  if (count <= 0) return const [];
  if (count == 1) return [extent / 2];
  final available = math.max(0.0, extent - cardExtent);
  final step = fillVariableSpace
      ? available / (count - 1)
      : math.min(cardExtent, available / (count - 1));
  return List.generate(count, (i) {
    final index = reverse ? count - 1 - i : i;
    return extent / 2 + (index - (count - 1) / 2) * step;
  });
}
