import 'package:dart_mappable/dart_mappable.dart';

import 'info.dart';
import 'table.dart';

part 'mode.mapper.dart';

@MappableClass()
final class GameMode with GameModeMappable {
  final String? script;
  final List<String> libraries;
  final String? preview;
  final ModePlayers? players;
  final Map<String, List<MarkerLayer>> markers;

  final Map<String, GameTable> tables;
  final Map<String, GameTeam> teams;

  GameMode({
    this.script,
    this.libraries = const [],
    this.preview,
    this.players,
    this.markers = const {},
    this.tables = const {},
    this.teams = const {},
  });
}

/// Human player counts for the mode picker. A null maximum means no fixed cap.
@MappableClass(ignoreNull: true, hook: _PlayerCountHook())
final class ModePlayers with ModePlayersMappable {
  final int min;
  final int? max;
  final int? recommended;

  ModePlayers({required this.min, this.max, this.recommended}) {
    if (min < 1) throw RangeError.range(min, 1, null, 'min');
    final limit = max;
    if (limit != null && limit < min) {
      throw RangeError.range(limit, min, null, 'max');
    }
    final count = recommended;
    if (count != null && (count < min || (limit != null && count > limit))) {
      throw RangeError.range(count, min, limit, 'recommended');
    }
  }
}

// dart_mappable's default int decoder rounds fractional JSON values.
final class _PlayerCountHook extends MappingHook {
  const _PlayerCountHook();

  @override
  Object? beforeDecode(Object? value) {
    if (value is Map) {
      for (final key in const ['min', 'max', 'recommended']) {
        if (value[key] != null && value[key] is! int) {
          throw FormatException('players.$key must be an integer');
        }
      }
    }
    return value;
  }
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
