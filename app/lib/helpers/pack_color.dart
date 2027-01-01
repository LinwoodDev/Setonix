import 'dart:ui';

/// Pack colors are #RRGGBB or #AARRGGBB.
Color? parsePackColor(String? hex) {
  if (hex == null || !hex.startsWith('#')) return null;
  final value = int.tryParse(hex.substring(1), radix: 16);
  if (value == null || value < 0) return null;
  return switch (hex.length) {
    7 => Color(0xFF000000 | value),
    9 => Color(value),
    _ => null,
  };
}
