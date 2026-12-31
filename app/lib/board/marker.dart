import 'dart:ui';

import 'package:flame/sprite.dart';
import 'package:flutter/painting.dart' show Alignment;
import 'package:setonix/helpers/asset.dart';
import 'package:setonix_api/setonix_api.dart';

/// Local marker styles and textures shared by every cell of a board.
class BoardMarkers {
  static const defaultStyles = <String, List<MarkerLayer>>{
    'move': [MarkerLayer(type: MarkerType.dot, color: '#008C84', scale: 0.3)],
    'capture': [
      MarkerLayer(type: MarkerType.ring, color: '#E57800', scale: 0.96),
    ],
    'check': [
      MarkerLayer(type: MarkerType.fill, color: '#ED233E', opacity: 0.42),
      MarkerLayer(type: MarkerType.corners, color: '#ED233E'),
    ],
    'selection': [MarkerLayer(type: MarkerType.border, color: '#FFCA45')],
  };
  static const _fallback = [
    MarkerLayer(type: MarkerType.corners, color: '#008C84'),
  ];

  Map<String, List<MarkerLayer>> _styles = const {};
  Map<String, Sprite> _sprites = const {};

  Future<void> configure(
    GameAssetManager assets,
    ItemLocation? mode,
    Map<String, List<MarkerLayer>> styles,
  ) async {
    _styles = styles;
    // A previous mode's pending loads can only populate its own cache.
    final sprites = _sprites = <String, Sprite>{};
    final textures = {
      for (final layers in styles.values)
        for (final layer in layers)
          if (layer.type == MarkerType.texture && layer.texture != null)
            layer.texture!,
    };
    await Future.wait(
      textures.map((texture) async {
        try {
          final sprite = await assets.loadSprite(
            texture,
            mode?.namespace ?? kCorePackId,
          );
          if (sprite != null) sprites[texture] = sprite;
        } catch (_) {
          // A broken pack texture uses the same fallback as a missing one.
        }
      }),
    );
  }

  static bool isForeground(MarkerLayer layer) =>
      layer.foreground ?? layer.type != MarkerType.fill;

  static Alignment alignmentFor(MarkerLayer layer) => switch (layer.alignment) {
    'topLeft' => Alignment.topLeft,
    'topRight' => Alignment.topRight,
    'bottomLeft' => Alignment.bottomLeft,
    'bottomRight' => Alignment.bottomRight,
    _ => Alignment.center,
  };

  void paint(
    Canvas canvas,
    Size size,
    String key, {
    required bool foreground,
    bool highContrast = false,
  }) {
    final layers = _styles[key] ?? defaultStyles[key] ?? _fallback;
    for (final layer in layers) {
      if (isForeground(layer) != foreground) continue;
      paintLayer(
        canvas,
        size,
        layer,
        sprite: _sprites[layer.texture],
        highContrast: highContrast,
      );
    }
  }

  static Color? _color(String? hex) {
    if (hex == null || hex.length != 7 || !hex.startsWith('#')) return null;
    final rgb = int.tryParse(hex.substring(1), radix: 16);
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }

  /// Draws a single layer in cell-local coordinates, also used in previews.
  static void paintLayer(
    Canvas canvas,
    Size size,
    MarkerLayer layer, {
    Sprite? sprite,
    bool highContrast = false,
  }) {
    if (size.isEmpty || layer.opacity <= 0 || layer.scale <= 0) return;
    final type = layer.type == MarkerType.texture && sprite == null
        ? MarkerType.corners
        : layer.type;
    final extent = switch (type) {
      MarkerType.dot || MarkerType.ring => Size.square(size.shortestSide),
      _ => size,
    };
    final rect = alignmentFor(layer)
        .inscribe(extent * layer.scale.clamp(0.0, 1.0), Offset.zero & size);
    final tint = _color(layer.color);
    final color = tint ?? const Color(0xFF008C84);
    final opacity = layer.opacity.clamp(0.0, 1.0);
    final paint = Paint()..color = color.withValues(alpha: opacity);
    final width = rect.shortestSide * (highContrast ? 0.085 : 0.065);
    final bounds = rect.deflate(highContrast ? width : width / 2);

    void drawShape(Paint brush) {
      switch (type) {
        case MarkerType.dot:
          canvas.drawOval(highContrast ? bounds : rect, brush);
        case MarkerType.ring:
          canvas.drawOval(bounds, brush);
        case MarkerType.border || MarkerType.fill || MarkerType.texture:
          canvas.drawRect(bounds, brush);
        case MarkerType.corners:
          final length = bounds.shortestSide * 0.22;
          final path = Path();
          for (final x in [bounds.left, bounds.right]) {
            for (final y in [bounds.top, bounds.bottom]) {
              path
                ..moveTo(x + (x == bounds.left ? length : -length), y)
                ..lineTo(x, y)
                ..lineTo(x, y + (y == bounds.top ? length : -length));
            }
          }
          canvas.drawPath(path, brush);
      }
    }

    switch (type) {
      case MarkerType.fill:
        canvas.drawRect(rect, paint);
      case MarkerType.texture:
        if (tint != null) {
          paint.colorFilter = ColorFilter.mode(tint, BlendMode.srcIn);
        }
        sprite!.renderRect(canvas, rect, overridePaint: paint);
      default:
        if (type != MarkerType.dot) {
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = width;
        }
    }
    if (highContrast) {
      final edge = color.computeLuminance() > 0.18
          ? const Color(0xFF000000)
          : const Color(0xFFFFFFFF);
      drawShape(
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * 2,
      );
    }
    if (type != MarkerType.fill && type != MarkerType.texture) drawShape(paint);
  }
}
