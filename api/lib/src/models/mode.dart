import 'package:dart_mappable/dart_mappable.dart';

import 'info.dart';
import 'table.dart';

part 'mode.mapper.dart';

@MappableClass()
final class GameMode with GameModeMappable {
  final String? script;
  final String? preview;
  final Map<String, List<MarkerLayer>> markers;

  final Map<String, GameTable> tables;
  final Map<String, GameTeam> teams;

  GameMode({
    this.script,
    this.preview,
    this.markers = const {},
    this.tables = const {},
    this.teams = const {},
  });
}

@MappableEnum()
enum MarkerType { dot, ring, corners, border, fill, texture }

@MappableClass()
final class MarkerLayer with MarkerLayerMappable {
  final MarkerType type;
  final String? color, texture, alignment;
  final double opacity, scale;
  final bool? foreground;

  const MarkerLayer({
    required this.type,
    this.color,
    this.texture,
    this.alignment,
    this.opacity = 1,
    this.scale = 1,
    this.foreground,
  });
}
