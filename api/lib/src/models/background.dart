import 'package:dart_mappable/dart_mappable.dart';

import 'vector.dart';
import 'visual.dart';

part 'background.mapper.dart';

@MappableClass()
class BackgroundDefinition extends VisualDefinition
    with BackgroundDefinitionMappable {
  final int priority;

  /// A single fill color or radial stops from the center to the outer edge.
  final List<String> colors;
  final String? dividerColor;

  BackgroundDefinition({
    super.offset,
    super.size,
    super.texture = '',
    this.colors = const [],
    this.dividerColor,
    this.priority = 0,
  });
}
