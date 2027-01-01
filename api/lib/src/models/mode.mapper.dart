// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'mode.dart';

/// @nodoc

class MarkerTypeMapper extends EnumMapper<MarkerType> {
  MarkerTypeMapper._();

  static MarkerTypeMapper? _instance;
  static MarkerTypeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MarkerTypeMapper._());
    }
    return _instance!;
  }

  static MarkerType fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  MarkerType decode(dynamic value) {
    switch (value) {
      case r'dot':
        return MarkerType.dot;
      case r'ring':
        return MarkerType.ring;
      case r'corners':
        return MarkerType.corners;
      case r'border':
        return MarkerType.border;
      case r'fill':
        return MarkerType.fill;
      case r'texture':
        return MarkerType.texture;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(MarkerType self) {
    switch (self) {
      case MarkerType.dot:
        return r'dot';
      case MarkerType.ring:
        return r'ring';
      case MarkerType.corners:
        return r'corners';
      case MarkerType.border:
        return r'border';
      case MarkerType.fill:
        return r'fill';
      case MarkerType.texture:
        return r'texture';
    }
  }
}

/// @nodoc

extension MarkerTypeMapperExtension on MarkerType {
  String toValue() {
    MarkerTypeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<MarkerType>(this) as String;
  }
}

/// @nodoc
class GameModeMapper extends ClassMapperBase<GameMode> {
  GameModeMapper._();

  static GameModeMapper? _instance;
  static GameModeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GameModeMapper._());
      ModePlayersMapper.ensureInitialized();
      MarkerLayerMapper.ensureInitialized();
      GameTableMapper.ensureInitialized();
      GameTeamMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GameMode';

  static String? _$script(GameMode v) => v.script;
  static const Field<GameMode, String> _f$script = Field(
    'script',
    _$script,
    opt: true,
  );
  static List<String> _$libraries(GameMode v) => v.libraries;
  static const Field<GameMode, List<String>> _f$libraries = Field(
    'libraries',
    _$libraries,
    opt: true,
    def: const [],
  );
  static String? _$preview(GameMode v) => v.preview;
  static const Field<GameMode, String> _f$preview = Field(
    'preview',
    _$preview,
    opt: true,
  );
  static ModePlayers? _$players(GameMode v) => v.players;
  static const Field<GameMode, ModePlayers> _f$players = Field(
    'players',
    _$players,
    opt: true,
  );
  static Map<String, List<MarkerLayer>> _$markers(GameMode v) => v.markers;
  static const Field<GameMode, Map<String, List<MarkerLayer>>> _f$markers =
      Field('markers', _$markers, opt: true, def: const {});
  static Map<String, GameTable> _$tables(GameMode v) => v.tables;
  static const Field<GameMode, Map<String, GameTable>> _f$tables = Field(
    'tables',
    _$tables,
    opt: true,
    def: const {},
  );
  static Map<String, GameTeam> _$teams(GameMode v) => v.teams;
  static const Field<GameMode, Map<String, GameTeam>> _f$teams = Field(
    'teams',
    _$teams,
    opt: true,
    def: const {},
  );

  @override
  final MappableFields<GameMode> fields = const {
    #script: _f$script,
    #libraries: _f$libraries,
    #preview: _f$preview,
    #players: _f$players,
    #markers: _f$markers,
    #tables: _f$tables,
    #teams: _f$teams,
  };

  static GameMode _instantiate(DecodingData data) {
    return GameMode(
      script: data.dec(_f$script),
      libraries: data.dec(_f$libraries),
      preview: data.dec(_f$preview),
      players: data.dec(_f$players),
      markers: data.dec(_f$markers),
      tables: data.dec(_f$tables),
      teams: data.dec(_f$teams),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GameMode fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GameMode>(map);
  }

  static GameMode fromJson(String json) {
    return ensureInitialized().decodeJson<GameMode>(json);
  }
}

/// @nodoc
mixin GameModeMappable {
  String toJson() {
    return GameModeMapper.ensureInitialized().encodeJson<GameMode>(
      this as GameMode,
    );
  }

  Map<String, dynamic> toMap() {
    return GameModeMapper.ensureInitialized().encodeMap<GameMode>(
      this as GameMode,
    );
  }

  GameModeCopyWith<GameMode, GameMode, GameMode> get copyWith =>
      _GameModeCopyWithImpl<GameMode, GameMode>(
        this as GameMode,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GameModeMapper.ensureInitialized().stringifyValue(this as GameMode);
  }

  @override
  bool operator ==(Object other) {
    return GameModeMapper.ensureInitialized().equalsValue(
      this as GameMode,
      other,
    );
  }

  @override
  int get hashCode {
    return GameModeMapper.ensureInitialized().hashValue(this as GameMode);
  }
}

/// @nodoc
extension GameModeValueCopy<$R, $Out> on ObjectCopyWith<$R, GameMode, $Out> {
  GameModeCopyWith<$R, GameMode, $Out> get $asGameMode =>
      $base.as((v, t, t2) => _GameModeCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class GameModeCopyWith<$R, $In extends GameMode, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get libraries;
  ModePlayersCopyWith<$R, ModePlayers, ModePlayers>? get players;
  MapCopyWith<
    $R,
    String,
    List<MarkerLayer>,
    ObjectCopyWith<$R, List<MarkerLayer>, List<MarkerLayer>>
  >
  get markers;
  MapCopyWith<
    $R,
    String,
    GameTable,
    GameTableCopyWith<$R, GameTable, GameTable>
  >
  get tables;
  MapCopyWith<$R, String, GameTeam, GameTeamCopyWith<$R, GameTeam, GameTeam>>
  get teams;
  $R call({
    String? script,
    List<String>? libraries,
    String? preview,
    ModePlayers? players,
    Map<String, List<MarkerLayer>>? markers,
    Map<String, GameTable>? tables,
    Map<String, GameTeam>? teams,
  });
  GameModeCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _GameModeCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GameMode, $Out>
    implements GameModeCopyWith<$R, GameMode, $Out> {
  _GameModeCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GameMode> $mapper =
      GameModeMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get libraries =>
      ListCopyWith(
        $value.libraries,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(libraries: v),
      );
  @override
  ModePlayersCopyWith<$R, ModePlayers, ModePlayers>? get players =>
      $value.players?.copyWith.$chain((v) => call(players: v));
  @override
  MapCopyWith<
    $R,
    String,
    List<MarkerLayer>,
    ObjectCopyWith<$R, List<MarkerLayer>, List<MarkerLayer>>
  >
  get markers => MapCopyWith(
    $value.markers,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(markers: v),
  );
  @override
  MapCopyWith<
    $R,
    String,
    GameTable,
    GameTableCopyWith<$R, GameTable, GameTable>
  >
  get tables => MapCopyWith(
    $value.tables,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(tables: v),
  );
  @override
  MapCopyWith<$R, String, GameTeam, GameTeamCopyWith<$R, GameTeam, GameTeam>>
  get teams => MapCopyWith(
    $value.teams,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(teams: v),
  );
  @override
  $R call({
    Object? script = $none,
    List<String>? libraries,
    Object? preview = $none,
    Object? players = $none,
    Map<String, List<MarkerLayer>>? markers,
    Map<String, GameTable>? tables,
    Map<String, GameTeam>? teams,
  }) => $apply(
    FieldCopyWithData({
      if (script != $none) #script: script,
      if (libraries != null) #libraries: libraries,
      if (preview != $none) #preview: preview,
      if (players != $none) #players: players,
      if (markers != null) #markers: markers,
      if (tables != null) #tables: tables,
      if (teams != null) #teams: teams,
    }),
  );
  @override
  GameMode $make(CopyWithData data) => GameMode(
    script: data.get(#script, or: $value.script),
    libraries: data.get(#libraries, or: $value.libraries),
    preview: data.get(#preview, or: $value.preview),
    players: data.get(#players, or: $value.players),
    markers: data.get(#markers, or: $value.markers),
    tables: data.get(#tables, or: $value.tables),
    teams: data.get(#teams, or: $value.teams),
  );

  @override
  GameModeCopyWith<$R2, GameMode, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GameModeCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class ModePlayersMapper extends ClassMapperBase<ModePlayers> {
  ModePlayersMapper._();

  static ModePlayersMapper? _instance;
  static ModePlayersMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ModePlayersMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ModePlayers';

  static int _$min(ModePlayers v) => v.min;
  static const Field<ModePlayers, int> _f$min = Field('min', _$min);
  static int? _$max(ModePlayers v) => v.max;
  static const Field<ModePlayers, int> _f$max = Field('max', _$max, opt: true);
  static int? _$recommended(ModePlayers v) => v.recommended;
  static const Field<ModePlayers, int> _f$recommended = Field(
    'recommended',
    _$recommended,
    opt: true,
  );

  @override
  final MappableFields<ModePlayers> fields = const {
    #min: _f$min,
    #max: _f$max,
    #recommended: _f$recommended,
  };
  @override
  final bool ignoreNull = true;

  @override
  final MappingHook hook = const _PlayerCountHook();
  static ModePlayers _instantiate(DecodingData data) {
    return ModePlayers(
      min: data.dec(_f$min),
      max: data.dec(_f$max),
      recommended: data.dec(_f$recommended),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ModePlayers fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ModePlayers>(map);
  }

  static ModePlayers fromJson(String json) {
    return ensureInitialized().decodeJson<ModePlayers>(json);
  }
}

/// @nodoc
mixin ModePlayersMappable {
  String toJson() {
    return ModePlayersMapper.ensureInitialized().encodeJson<ModePlayers>(
      this as ModePlayers,
    );
  }

  Map<String, dynamic> toMap() {
    return ModePlayersMapper.ensureInitialized().encodeMap<ModePlayers>(
      this as ModePlayers,
    );
  }

  ModePlayersCopyWith<ModePlayers, ModePlayers, ModePlayers> get copyWith =>
      _ModePlayersCopyWithImpl<ModePlayers, ModePlayers>(
        this as ModePlayers,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ModePlayersMapper.ensureInitialized().stringifyValue(
      this as ModePlayers,
    );
  }

  @override
  bool operator ==(Object other) {
    return ModePlayersMapper.ensureInitialized().equalsValue(
      this as ModePlayers,
      other,
    );
  }

  @override
  int get hashCode {
    return ModePlayersMapper.ensureInitialized().hashValue(this as ModePlayers);
  }
}

/// @nodoc
extension ModePlayersValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ModePlayers, $Out> {
  ModePlayersCopyWith<$R, ModePlayers, $Out> get $asModePlayers =>
      $base.as((v, t, t2) => _ModePlayersCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class ModePlayersCopyWith<$R, $In extends ModePlayers, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? min, int? max, int? recommended});
  ModePlayersCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _ModePlayersCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ModePlayers, $Out>
    implements ModePlayersCopyWith<$R, ModePlayers, $Out> {
  _ModePlayersCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ModePlayers> $mapper =
      ModePlayersMapper.ensureInitialized();
  @override
  $R call({int? min, Object? max = $none, Object? recommended = $none}) =>
      $apply(
        FieldCopyWithData({
          if (min != null) #min: min,
          if (max != $none) #max: max,
          if (recommended != $none) #recommended: recommended,
        }),
      );
  @override
  ModePlayers $make(CopyWithData data) => ModePlayers(
    min: data.get(#min, or: $value.min),
    max: data.get(#max, or: $value.max),
    recommended: data.get(#recommended, or: $value.recommended),
  );

  @override
  ModePlayersCopyWith<$R2, ModePlayers, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ModePlayersCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class MarkerLayerMapper extends ClassMapperBase<MarkerLayer> {
  MarkerLayerMapper._();

  static MarkerLayerMapper? _instance;
  static MarkerLayerMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = MarkerLayerMapper._());
      MarkerTypeMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'MarkerLayer';

  static MarkerType _$type(MarkerLayer v) => v.type;
  static const Field<MarkerLayer, MarkerType> _f$type = Field('type', _$type);
  static String? _$color(MarkerLayer v) => v.color;
  static const Field<MarkerLayer, String> _f$color = Field(
    'color',
    _$color,
    opt: true,
  );
  static String? _$texture(MarkerLayer v) => v.texture;
  static const Field<MarkerLayer, String> _f$texture = Field(
    'texture',
    _$texture,
    opt: true,
  );
  static String? _$alignment(MarkerLayer v) => v.alignment;
  static const Field<MarkerLayer, String> _f$alignment = Field(
    'alignment',
    _$alignment,
    opt: true,
  );
  static double _$opacity(MarkerLayer v) => v.opacity;
  static const Field<MarkerLayer, double> _f$opacity = Field(
    'opacity',
    _$opacity,
    opt: true,
    def: 1,
  );
  static double _$scale(MarkerLayer v) => v.scale;
  static const Field<MarkerLayer, double> _f$scale = Field(
    'scale',
    _$scale,
    opt: true,
    def: 1,
  );
  static bool? _$foreground(MarkerLayer v) => v.foreground;
  static const Field<MarkerLayer, bool> _f$foreground = Field(
    'foreground',
    _$foreground,
    opt: true,
  );

  @override
  final MappableFields<MarkerLayer> fields = const {
    #type: _f$type,
    #color: _f$color,
    #texture: _f$texture,
    #alignment: _f$alignment,
    #opacity: _f$opacity,
    #scale: _f$scale,
    #foreground: _f$foreground,
  };

  static MarkerLayer _instantiate(DecodingData data) {
    return MarkerLayer(
      type: data.dec(_f$type),
      color: data.dec(_f$color),
      texture: data.dec(_f$texture),
      alignment: data.dec(_f$alignment),
      opacity: data.dec(_f$opacity),
      scale: data.dec(_f$scale),
      foreground: data.dec(_f$foreground),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static MarkerLayer fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<MarkerLayer>(map);
  }

  static MarkerLayer fromJson(String json) {
    return ensureInitialized().decodeJson<MarkerLayer>(json);
  }
}

/// @nodoc
mixin MarkerLayerMappable {
  String toJson() {
    return MarkerLayerMapper.ensureInitialized().encodeJson<MarkerLayer>(
      this as MarkerLayer,
    );
  }

  Map<String, dynamic> toMap() {
    return MarkerLayerMapper.ensureInitialized().encodeMap<MarkerLayer>(
      this as MarkerLayer,
    );
  }

  MarkerLayerCopyWith<MarkerLayer, MarkerLayer, MarkerLayer> get copyWith =>
      _MarkerLayerCopyWithImpl<MarkerLayer, MarkerLayer>(
        this as MarkerLayer,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return MarkerLayerMapper.ensureInitialized().stringifyValue(
      this as MarkerLayer,
    );
  }

  @override
  bool operator ==(Object other) {
    return MarkerLayerMapper.ensureInitialized().equalsValue(
      this as MarkerLayer,
      other,
    );
  }

  @override
  int get hashCode {
    return MarkerLayerMapper.ensureInitialized().hashValue(this as MarkerLayer);
  }
}

/// @nodoc
extension MarkerLayerValueCopy<$R, $Out>
    on ObjectCopyWith<$R, MarkerLayer, $Out> {
  MarkerLayerCopyWith<$R, MarkerLayer, $Out> get $asMarkerLayer =>
      $base.as((v, t, t2) => _MarkerLayerCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class MarkerLayerCopyWith<$R, $In extends MarkerLayer, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    MarkerType? type,
    String? color,
    String? texture,
    String? alignment,
    double? opacity,
    double? scale,
    bool? foreground,
  });
  MarkerLayerCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _MarkerLayerCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, MarkerLayer, $Out>
    implements MarkerLayerCopyWith<$R, MarkerLayer, $Out> {
  _MarkerLayerCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<MarkerLayer> $mapper =
      MarkerLayerMapper.ensureInitialized();
  @override
  $R call({
    MarkerType? type,
    Object? color = $none,
    Object? texture = $none,
    Object? alignment = $none,
    double? opacity,
    double? scale,
    Object? foreground = $none,
  }) => $apply(
    FieldCopyWithData({
      if (type != null) #type: type,
      if (color != $none) #color: color,
      if (texture != $none) #texture: texture,
      if (alignment != $none) #alignment: alignment,
      if (opacity != null) #opacity: opacity,
      if (scale != null) #scale: scale,
      if (foreground != $none) #foreground: foreground,
    }),
  );
  @override
  MarkerLayer $make(CopyWithData data) => MarkerLayer(
    type: data.get(#type, or: $value.type),
    color: data.get(#color, or: $value.color),
    texture: data.get(#texture, or: $value.texture),
    alignment: data.get(#alignment, or: $value.alignment),
    opacity: data.get(#opacity, or: $value.opacity),
    scale: data.get(#scale, or: $value.scale),
    foreground: data.get(#foreground, or: $value.foreground),
  );

  @override
  MarkerLayerCopyWith<$R2, MarkerLayer, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _MarkerLayerCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

