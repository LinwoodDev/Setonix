// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'definition.dart';

/// @nodoc

class FigureEdgeMapper extends EnumMapper<FigureEdge> {
  FigureEdgeMapper._();

  static FigureEdgeMapper? _instance;
  static FigureEdgeMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FigureEdgeMapper._());
    }
    return _instance!;
  }

  static FigureEdge fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  FigureEdge decode(dynamic value) {
    switch (value) {
      case r'top':
        return FigureEdge.top;
      case r'right':
        return FigureEdge.right;
      case r'bottom':
        return FigureEdge.bottom;
      case r'left':
        return FigureEdge.left;
      default:
        throw MapperException.unknownEnumValue(value);
    }
  }

  @override
  dynamic encode(FigureEdge self) {
    switch (self) {
      case FigureEdge.top:
        return r'top';
      case FigureEdge.right:
        return r'right';
      case FigureEdge.bottom:
        return r'bottom';
      case FigureEdge.left:
        return r'left';
    }
  }
}

/// @nodoc

extension FigureEdgeMapperExtension on FigureEdge {
  String toValue() {
    FigureEdgeMapper.ensureInitialized();
    return MapperContainer.globals.toValue<FigureEdge>(this) as String;
  }
}

/// @nodoc
class FigureDefinitionMapper extends ClassMapperBase<FigureDefinition> {
  FigureDefinitionMapper._();

  static FigureDefinitionMapper? _instance;
  static FigureDefinitionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FigureDefinitionMapper._());
      VariationDefinitionMapper.ensureInitialized();
      FigureBackDefinitionMapper.ensureInitialized();
      FigureStackArtMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FigureDefinition';

  static Map<String, VariationDefinition> _$variations(FigureDefinition v) =>
      v.variations;
  static const Field<FigureDefinition, Map<String, VariationDefinition>>
  _f$variations = Field('variations', _$variations, opt: true, def: const {});
  static bool _$rollable(FigureDefinition v) => v.rollable;
  static const Field<FigureDefinition, bool> _f$rollable = Field(
    'rollable',
    _$rollable,
    opt: true,
    def: false,
  );
  static FigureBackDefinition _$back(FigureDefinition v) => v.back;
  static const Field<FigureDefinition, FigureBackDefinition> _f$back = Field(
    'back',
    _$back,
  );
  static FigureStackArt? _$stackArt(FigureDefinition v) => v.stackArt;
  static const Field<FigureDefinition, FigureStackArt> _f$stackArt = Field(
    'stackArt',
    _$stackArt,
    opt: true,
  );

  @override
  final MappableFields<FigureDefinition> fields = const {
    #variations: _f$variations,
    #rollable: _f$rollable,
    #back: _f$back,
    #stackArt: _f$stackArt,
  };
  @override
  final bool ignoreNull = true;

  static FigureDefinition _instantiate(DecodingData data) {
    return FigureDefinition(
      variations: data.dec(_f$variations),
      rollable: data.dec(_f$rollable),
      back: data.dec(_f$back),
      stackArt: data.dec(_f$stackArt),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static FigureDefinition fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<FigureDefinition>(map);
  }

  static FigureDefinition fromJson(String json) {
    return ensureInitialized().decodeJson<FigureDefinition>(json);
  }
}

/// @nodoc
mixin FigureDefinitionMappable {
  String toJson() {
    return FigureDefinitionMapper.ensureInitialized()
        .encodeJson<FigureDefinition>(this as FigureDefinition);
  }

  Map<String, dynamic> toMap() {
    return FigureDefinitionMapper.ensureInitialized()
        .encodeMap<FigureDefinition>(this as FigureDefinition);
  }

  FigureDefinitionCopyWith<FigureDefinition, FigureDefinition, FigureDefinition>
  get copyWith =>
      _FigureDefinitionCopyWithImpl<FigureDefinition, FigureDefinition>(
        this as FigureDefinition,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return FigureDefinitionMapper.ensureInitialized().stringifyValue(
      this as FigureDefinition,
    );
  }

  @override
  bool operator ==(Object other) {
    return FigureDefinitionMapper.ensureInitialized().equalsValue(
      this as FigureDefinition,
      other,
    );
  }

  @override
  int get hashCode {
    return FigureDefinitionMapper.ensureInitialized().hashValue(
      this as FigureDefinition,
    );
  }
}

/// @nodoc
extension FigureDefinitionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FigureDefinition, $Out> {
  FigureDefinitionCopyWith<$R, FigureDefinition, $Out>
  get $asFigureDefinition =>
      $base.as((v, t, t2) => _FigureDefinitionCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class FigureDefinitionCopyWith<$R, $In extends FigureDefinition, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<
    $R,
    String,
    VariationDefinition,
    VariationDefinitionCopyWith<$R, VariationDefinition, VariationDefinition>
  >
  get variations;
  FigureBackDefinitionCopyWith<$R, FigureBackDefinition, FigureBackDefinition>
  get back;
  FigureStackArtCopyWith<$R, FigureStackArt, FigureStackArt>? get stackArt;
  $R call({
    Map<String, VariationDefinition>? variations,
    bool? rollable,
    FigureBackDefinition? back,
    FigureStackArt? stackArt,
  });
  FigureDefinitionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

/// @nodoc
class _FigureDefinitionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FigureDefinition, $Out>
    implements FigureDefinitionCopyWith<$R, FigureDefinition, $Out> {
  _FigureDefinitionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FigureDefinition> $mapper =
      FigureDefinitionMapper.ensureInitialized();
  @override
  MapCopyWith<
    $R,
    String,
    VariationDefinition,
    VariationDefinitionCopyWith<$R, VariationDefinition, VariationDefinition>
  >
  get variations => MapCopyWith(
    $value.variations,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(variations: v),
  );
  @override
  FigureBackDefinitionCopyWith<$R, FigureBackDefinition, FigureBackDefinition>
  get back => $value.back.copyWith.$chain((v) => call(back: v));
  @override
  FigureStackArtCopyWith<$R, FigureStackArt, FigureStackArt>? get stackArt =>
      $value.stackArt?.copyWith.$chain((v) => call(stackArt: v));
  @override
  $R call({
    Map<String, VariationDefinition>? variations,
    bool? rollable,
    FigureBackDefinition? back,
    Object? stackArt = $none,
  }) => $apply(
    FieldCopyWithData({
      if (variations != null) #variations: variations,
      if (rollable != null) #rollable: rollable,
      if (back != null) #back: back,
      if (stackArt != $none) #stackArt: stackArt,
    }),
  );
  @override
  FigureDefinition $make(CopyWithData data) => FigureDefinition(
    variations: data.get(#variations, or: $value.variations),
    rollable: data.get(#rollable, or: $value.rollable),
    back: data.get(#back, or: $value.back),
    stackArt: data.get(#stackArt, or: $value.stackArt),
  );

  @override
  FigureDefinitionCopyWith<$R2, FigureDefinition, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _FigureDefinitionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class VariationDefinitionMapper extends ClassMapperBase<VariationDefinition> {
  VariationDefinitionMapper._();

  static VariationDefinitionMapper? _instance;
  static VariationDefinitionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = VariationDefinitionMapper._());
      VisualDefinitionMapper.ensureInitialized();
      VectorDefinitionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'VariationDefinition';

  static String? _$category(VariationDefinition v) => v.category;
  static const Field<VariationDefinition, String> _f$category = Field(
    'category',
    _$category,
    opt: true,
  );
  static String _$texture(VariationDefinition v) => v.texture;
  static const Field<VariationDefinition, String> _f$texture = Field(
    'texture',
    _$texture,
  );
  static VectorDefinition _$offset(VariationDefinition v) => v.offset;
  static const Field<VariationDefinition, VectorDefinition> _f$offset = Field(
    'offset',
    _$offset,
    opt: true,
    def: VectorDefinition.zero,
  );
  static VectorDefinition? _$size(VariationDefinition v) => v.size;
  static const Field<VariationDefinition, VectorDefinition> _f$size = Field(
    'size',
    _$size,
    opt: true,
  );

  @override
  final MappableFields<VariationDefinition> fields = const {
    #category: _f$category,
    #texture: _f$texture,
    #offset: _f$offset,
    #size: _f$size,
  };

  static VariationDefinition _instantiate(DecodingData data) {
    return VariationDefinition(
      category: data.dec(_f$category),
      texture: data.dec(_f$texture),
      offset: data.dec(_f$offset),
      size: data.dec(_f$size),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static VariationDefinition fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<VariationDefinition>(map);
  }

  static VariationDefinition fromJson(String json) {
    return ensureInitialized().decodeJson<VariationDefinition>(json);
  }
}

/// @nodoc
mixin VariationDefinitionMappable {
  String toJson() {
    return VariationDefinitionMapper.ensureInitialized()
        .encodeJson<VariationDefinition>(this as VariationDefinition);
  }

  Map<String, dynamic> toMap() {
    return VariationDefinitionMapper.ensureInitialized()
        .encodeMap<VariationDefinition>(this as VariationDefinition);
  }

  VariationDefinitionCopyWith<
    VariationDefinition,
    VariationDefinition,
    VariationDefinition
  >
  get copyWith =>
      _VariationDefinitionCopyWithImpl<
        VariationDefinition,
        VariationDefinition
      >(this as VariationDefinition, $identity, $identity);
  @override
  String toString() {
    return VariationDefinitionMapper.ensureInitialized().stringifyValue(
      this as VariationDefinition,
    );
  }

  @override
  bool operator ==(Object other) {
    return VariationDefinitionMapper.ensureInitialized().equalsValue(
      this as VariationDefinition,
      other,
    );
  }

  @override
  int get hashCode {
    return VariationDefinitionMapper.ensureInitialized().hashValue(
      this as VariationDefinition,
    );
  }
}

/// @nodoc
extension VariationDefinitionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, VariationDefinition, $Out> {
  VariationDefinitionCopyWith<$R, VariationDefinition, $Out>
  get $asVariationDefinition => $base.as(
    (v, t, t2) => _VariationDefinitionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

/// @nodoc
abstract class VariationDefinitionCopyWith<
  $R,
  $In extends VariationDefinition,
  $Out
>
    implements VisualDefinitionCopyWith<$R, $In, $Out> {
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset;
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>? get size;
  @override
  $R call({
    String? category,
    String? texture,
    VectorDefinition? offset,
    VectorDefinition? size,
  });
  VariationDefinitionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

/// @nodoc
class _VariationDefinitionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, VariationDefinition, $Out>
    implements VariationDefinitionCopyWith<$R, VariationDefinition, $Out> {
  _VariationDefinitionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<VariationDefinition> $mapper =
      VariationDefinitionMapper.ensureInitialized();
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset =>
      $value.offset.copyWith.$chain((v) => call(offset: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>? get size =>
      $value.size?.copyWith.$chain((v) => call(size: v));
  @override
  $R call({
    Object? category = $none,
    String? texture,
    VectorDefinition? offset,
    Object? size = $none,
  }) => $apply(
    FieldCopyWithData({
      if (category != $none) #category: category,
      if (texture != null) #texture: texture,
      if (offset != null) #offset: offset,
      if (size != $none) #size: size,
    }),
  );
  @override
  VariationDefinition $make(CopyWithData data) => VariationDefinition(
    category: data.get(#category, or: $value.category),
    texture: data.get(#texture, or: $value.texture),
    offset: data.get(#offset, or: $value.offset),
    size: data.get(#size, or: $value.size),
  );

  @override
  VariationDefinitionCopyWith<$R2, VariationDefinition, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _VariationDefinitionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class FigureBackDefinitionMapper extends ClassMapperBase<FigureBackDefinition> {
  FigureBackDefinitionMapper._();

  static FigureBackDefinitionMapper? _instance;
  static FigureBackDefinitionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FigureBackDefinitionMapper._());
      VisualDefinitionMapper.ensureInitialized();
      VectorDefinitionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FigureBackDefinition';

  static String _$texture(FigureBackDefinition v) => v.texture;
  static const Field<FigureBackDefinition, String> _f$texture = Field(
    'texture',
    _$texture,
  );
  static VectorDefinition _$offset(FigureBackDefinition v) => v.offset;
  static const Field<FigureBackDefinition, VectorDefinition> _f$offset = Field(
    'offset',
    _$offset,
    opt: true,
    def: VectorDefinition.zero,
  );
  static VectorDefinition? _$size(FigureBackDefinition v) => v.size;
  static const Field<FigureBackDefinition, VectorDefinition> _f$size = Field(
    'size',
    _$size,
    opt: true,
  );

  @override
  final MappableFields<FigureBackDefinition> fields = const {
    #texture: _f$texture,
    #offset: _f$offset,
    #size: _f$size,
  };

  static FigureBackDefinition _instantiate(DecodingData data) {
    return FigureBackDefinition(
      texture: data.dec(_f$texture),
      offset: data.dec(_f$offset),
      size: data.dec(_f$size),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static FigureBackDefinition fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<FigureBackDefinition>(map);
  }

  static FigureBackDefinition fromJson(String json) {
    return ensureInitialized().decodeJson<FigureBackDefinition>(json);
  }
}

/// @nodoc
mixin FigureBackDefinitionMappable {
  String toJson() {
    return FigureBackDefinitionMapper.ensureInitialized()
        .encodeJson<FigureBackDefinition>(this as FigureBackDefinition);
  }

  Map<String, dynamic> toMap() {
    return FigureBackDefinitionMapper.ensureInitialized()
        .encodeMap<FigureBackDefinition>(this as FigureBackDefinition);
  }

  FigureBackDefinitionCopyWith<
    FigureBackDefinition,
    FigureBackDefinition,
    FigureBackDefinition
  >
  get copyWith =>
      _FigureBackDefinitionCopyWithImpl<
        FigureBackDefinition,
        FigureBackDefinition
      >(this as FigureBackDefinition, $identity, $identity);
  @override
  String toString() {
    return FigureBackDefinitionMapper.ensureInitialized().stringifyValue(
      this as FigureBackDefinition,
    );
  }

  @override
  bool operator ==(Object other) {
    return FigureBackDefinitionMapper.ensureInitialized().equalsValue(
      this as FigureBackDefinition,
      other,
    );
  }

  @override
  int get hashCode {
    return FigureBackDefinitionMapper.ensureInitialized().hashValue(
      this as FigureBackDefinition,
    );
  }
}

/// @nodoc
extension FigureBackDefinitionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FigureBackDefinition, $Out> {
  FigureBackDefinitionCopyWith<$R, FigureBackDefinition, $Out>
  get $asFigureBackDefinition => $base.as(
    (v, t, t2) => _FigureBackDefinitionCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

/// @nodoc
abstract class FigureBackDefinitionCopyWith<
  $R,
  $In extends FigureBackDefinition,
  $Out
>
    implements VisualDefinitionCopyWith<$R, $In, $Out> {
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset;
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>? get size;
  @override
  $R call({String? texture, VectorDefinition? offset, VectorDefinition? size});
  FigureBackDefinitionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

/// @nodoc
class _FigureBackDefinitionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FigureBackDefinition, $Out>
    implements FigureBackDefinitionCopyWith<$R, FigureBackDefinition, $Out> {
  _FigureBackDefinitionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FigureBackDefinition> $mapper =
      FigureBackDefinitionMapper.ensureInitialized();
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset =>
      $value.offset.copyWith.$chain((v) => call(offset: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>? get size =>
      $value.size?.copyWith.$chain((v) => call(size: v));
  @override
  $R call({String? texture, VectorDefinition? offset, Object? size = $none}) =>
      $apply(
        FieldCopyWithData({
          if (texture != null) #texture: texture,
          if (offset != null) #offset: offset,
          if (size != $none) #size: size,
        }),
      );
  @override
  FigureBackDefinition $make(CopyWithData data) => FigureBackDefinition(
    texture: data.get(#texture, or: $value.texture),
    offset: data.get(#offset, or: $value.offset),
    size: data.get(#size, or: $value.size),
  );

  @override
  FigureBackDefinitionCopyWith<$R2, FigureBackDefinition, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _FigureBackDefinitionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class FigureStackArtMapper extends ClassMapperBase<FigureStackArt> {
  FigureStackArtMapper._();

  static FigureStackArtMapper? _instance;
  static FigureStackArtMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FigureStackArtMapper._());
      VectorDefinitionMapper.ensureInitialized();
      FigurePatchMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FigureStackArt';

  static String _$texture(FigureStackArt v) => v.texture;
  static const Field<FigureStackArt, String> _f$texture = Field(
    'texture',
    _$texture,
  );
  static VectorDefinition _$size(FigureStackArt v) => v.size;
  static const Field<FigureStackArt, VectorDefinition> _f$size = Field(
    'size',
    _$size,
  );
  static List<FigurePatch> _$top(FigureStackArt v) => v.top;
  static const Field<FigureStackArt, List<FigurePatch>> _f$top = Field(
    'top',
    _$top,
    opt: true,
    def: const [],
  );
  static List<FigurePatch> _$right(FigureStackArt v) => v.right;
  static const Field<FigureStackArt, List<FigurePatch>> _f$right = Field(
    'right',
    _$right,
    opt: true,
    def: const [],
  );
  static List<FigurePatch> _$bottom(FigureStackArt v) => v.bottom;
  static const Field<FigureStackArt, List<FigurePatch>> _f$bottom = Field(
    'bottom',
    _$bottom,
    opt: true,
    def: const [],
  );
  static List<FigurePatch> _$left(FigureStackArt v) => v.left;
  static const Field<FigureStackArt, List<FigurePatch>> _f$left = Field(
    'left',
    _$left,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<FigureStackArt> fields = const {
    #texture: _f$texture,
    #size: _f$size,
    #top: _f$top,
    #right: _f$right,
    #bottom: _f$bottom,
    #left: _f$left,
  };

  static FigureStackArt _instantiate(DecodingData data) {
    return FigureStackArt(
      texture: data.dec(_f$texture),
      size: data.dec(_f$size),
      top: data.dec(_f$top),
      right: data.dec(_f$right),
      bottom: data.dec(_f$bottom),
      left: data.dec(_f$left),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static FigureStackArt fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<FigureStackArt>(map);
  }

  static FigureStackArt fromJson(String json) {
    return ensureInitialized().decodeJson<FigureStackArt>(json);
  }
}

/// @nodoc
mixin FigureStackArtMappable {
  String toJson() {
    return FigureStackArtMapper.ensureInitialized().encodeJson<FigureStackArt>(
      this as FigureStackArt,
    );
  }

  Map<String, dynamic> toMap() {
    return FigureStackArtMapper.ensureInitialized().encodeMap<FigureStackArt>(
      this as FigureStackArt,
    );
  }

  FigureStackArtCopyWith<FigureStackArt, FigureStackArt, FigureStackArt>
  get copyWith => _FigureStackArtCopyWithImpl<FigureStackArt, FigureStackArt>(
    this as FigureStackArt,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return FigureStackArtMapper.ensureInitialized().stringifyValue(
      this as FigureStackArt,
    );
  }

  @override
  bool operator ==(Object other) {
    return FigureStackArtMapper.ensureInitialized().equalsValue(
      this as FigureStackArt,
      other,
    );
  }

  @override
  int get hashCode {
    return FigureStackArtMapper.ensureInitialized().hashValue(
      this as FigureStackArt,
    );
  }
}

/// @nodoc
extension FigureStackArtValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FigureStackArt, $Out> {
  FigureStackArtCopyWith<$R, FigureStackArt, $Out> get $asFigureStackArt =>
      $base.as((v, t, t2) => _FigureStackArtCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class FigureStackArtCopyWith<$R, $In extends FigureStackArt, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get size;
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get top;
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get right;
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get bottom;
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get left;
  $R call({
    String? texture,
    VectorDefinition? size,
    List<FigurePatch>? top,
    List<FigurePatch>? right,
    List<FigurePatch>? bottom,
    List<FigurePatch>? left,
  });
  FigureStackArtCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

/// @nodoc
class _FigureStackArtCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FigureStackArt, $Out>
    implements FigureStackArtCopyWith<$R, FigureStackArt, $Out> {
  _FigureStackArtCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FigureStackArt> $mapper =
      FigureStackArtMapper.ensureInitialized();
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get size =>
      $value.size.copyWith.$chain((v) => call(size: v));
  @override
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get top => ListCopyWith(
    $value.top,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(top: v),
  );
  @override
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get right => ListCopyWith(
    $value.right,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(right: v),
  );
  @override
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get bottom => ListCopyWith(
    $value.bottom,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(bottom: v),
  );
  @override
  ListCopyWith<
    $R,
    FigurePatch,
    FigurePatchCopyWith<$R, FigurePatch, FigurePatch>
  >
  get left => ListCopyWith(
    $value.left,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(left: v),
  );
  @override
  $R call({
    String? texture,
    VectorDefinition? size,
    List<FigurePatch>? top,
    List<FigurePatch>? right,
    List<FigurePatch>? bottom,
    List<FigurePatch>? left,
  }) => $apply(
    FieldCopyWithData({
      if (texture != null) #texture: texture,
      if (size != null) #size: size,
      if (top != null) #top: top,
      if (right != null) #right: right,
      if (bottom != null) #bottom: bottom,
      if (left != null) #left: left,
    }),
  );
  @override
  FigureStackArt $make(CopyWithData data) => FigureStackArt(
    texture: data.get(#texture, or: $value.texture),
    size: data.get(#size, or: $value.size),
    top: data.get(#top, or: $value.top),
    right: data.get(#right, or: $value.right),
    bottom: data.get(#bottom, or: $value.bottom),
    left: data.get(#left, or: $value.left),
  );

  @override
  FigureStackArtCopyWith<$R2, FigureStackArt, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _FigureStackArtCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class FigurePatchMapper extends ClassMapperBase<FigurePatch> {
  FigurePatchMapper._();

  static FigurePatchMapper? _instance;
  static FigurePatchMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FigurePatchMapper._());
      VectorDefinitionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'FigurePatch';

  static VectorDefinition _$source(FigurePatch v) => v.source;
  static const Field<FigurePatch, VectorDefinition> _f$source = Field(
    'source',
    _$source,
  );
  static VectorDefinition _$sourceSize(FigurePatch v) => v.sourceSize;
  static const Field<FigurePatch, VectorDefinition> _f$sourceSize = Field(
    'sourceSize',
    _$sourceSize,
  );
  static VectorDefinition _$offset(FigurePatch v) => v.offset;
  static const Field<FigurePatch, VectorDefinition> _f$offset = Field(
    'offset',
    _$offset,
  );
  static VectorDefinition _$size(FigurePatch v) => v.size;
  static const Field<FigurePatch, VectorDefinition> _f$size = Field(
    'size',
    _$size,
  );

  @override
  final MappableFields<FigurePatch> fields = const {
    #source: _f$source,
    #sourceSize: _f$sourceSize,
    #offset: _f$offset,
    #size: _f$size,
  };

  static FigurePatch _instantiate(DecodingData data) {
    return FigurePatch(
      source: data.dec(_f$source),
      sourceSize: data.dec(_f$sourceSize),
      offset: data.dec(_f$offset),
      size: data.dec(_f$size),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static FigurePatch fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<FigurePatch>(map);
  }

  static FigurePatch fromJson(String json) {
    return ensureInitialized().decodeJson<FigurePatch>(json);
  }
}

/// @nodoc
mixin FigurePatchMappable {
  String toJson() {
    return FigurePatchMapper.ensureInitialized().encodeJson<FigurePatch>(
      this as FigurePatch,
    );
  }

  Map<String, dynamic> toMap() {
    return FigurePatchMapper.ensureInitialized().encodeMap<FigurePatch>(
      this as FigurePatch,
    );
  }

  FigurePatchCopyWith<FigurePatch, FigurePatch, FigurePatch> get copyWith =>
      _FigurePatchCopyWithImpl<FigurePatch, FigurePatch>(
        this as FigurePatch,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return FigurePatchMapper.ensureInitialized().stringifyValue(
      this as FigurePatch,
    );
  }

  @override
  bool operator ==(Object other) {
    return FigurePatchMapper.ensureInitialized().equalsValue(
      this as FigurePatch,
      other,
    );
  }

  @override
  int get hashCode {
    return FigurePatchMapper.ensureInitialized().hashValue(this as FigurePatch);
  }
}

/// @nodoc
extension FigurePatchValueCopy<$R, $Out>
    on ObjectCopyWith<$R, FigurePatch, $Out> {
  FigurePatchCopyWith<$R, FigurePatch, $Out> get $asFigurePatch =>
      $base.as((v, t, t2) => _FigurePatchCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class FigurePatchCopyWith<$R, $In extends FigurePatch, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get source;
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>
  get sourceSize;
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset;
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get size;
  $R call({
    VectorDefinition? source,
    VectorDefinition? sourceSize,
    VectorDefinition? offset,
    VectorDefinition? size,
  });
  FigurePatchCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _FigurePatchCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, FigurePatch, $Out>
    implements FigurePatchCopyWith<$R, FigurePatch, $Out> {
  _FigurePatchCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<FigurePatch> $mapper =
      FigurePatchMapper.ensureInitialized();
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get source =>
      $value.source.copyWith.$chain((v) => call(source: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>
  get sourceSize =>
      $value.sourceSize.copyWith.$chain((v) => call(sourceSize: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset =>
      $value.offset.copyWith.$chain((v) => call(offset: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get size =>
      $value.size.copyWith.$chain((v) => call(size: v));
  @override
  $R call({
    VectorDefinition? source,
    VectorDefinition? sourceSize,
    VectorDefinition? offset,
    VectorDefinition? size,
  }) => $apply(
    FieldCopyWithData({
      if (source != null) #source: source,
      if (sourceSize != null) #sourceSize: sourceSize,
      if (offset != null) #offset: offset,
      if (size != null) #size: size,
    }),
  );
  @override
  FigurePatch $make(CopyWithData data) => FigurePatch(
    source: data.get(#source, or: $value.source),
    sourceSize: data.get(#sourceSize, or: $value.sourceSize),
    offset: data.get(#offset, or: $value.offset),
    size: data.get(#size, or: $value.size),
  );

  @override
  FigurePatchCopyWith<$R2, FigurePatch, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _FigurePatchCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class BoardDefinitionMapper extends ClassMapperBase<BoardDefinition> {
  BoardDefinitionMapper._();

  static BoardDefinitionMapper? _instance;
  static BoardDefinitionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardDefinitionMapper._());
      VisualDefinitionMapper.ensureInitialized();
      VectorDefinitionMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardDefinition';

  static VectorDefinition _$offset(BoardDefinition v) => v.offset;
  static const Field<BoardDefinition, VectorDefinition> _f$offset = Field(
    'offset',
    _$offset,
    opt: true,
    def: VectorDefinition.zero,
  );
  static VectorDefinition? _$size(BoardDefinition v) => v.size;
  static const Field<BoardDefinition, VectorDefinition> _f$size = Field(
    'size',
    _$size,
    opt: true,
  );
  static String _$texture(BoardDefinition v) => v.texture;
  static const Field<BoardDefinition, String> _f$texture = Field(
    'texture',
    _$texture,
  );
  static VectorDefinition _$tiles(BoardDefinition v) => v.tiles;
  static const Field<BoardDefinition, VectorDefinition> _f$tiles = Field(
    'tiles',
    _$tiles,
    opt: true,
    def: VectorDefinition.one,
  );

  @override
  final MappableFields<BoardDefinition> fields = const {
    #offset: _f$offset,
    #size: _f$size,
    #texture: _f$texture,
    #tiles: _f$tiles,
  };

  static BoardDefinition _instantiate(DecodingData data) {
    return BoardDefinition(
      offset: data.dec(_f$offset),
      size: data.dec(_f$size),
      texture: data.dec(_f$texture),
      tiles: data.dec(_f$tiles),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static BoardDefinition fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<BoardDefinition>(map);
  }

  static BoardDefinition fromJson(String json) {
    return ensureInitialized().decodeJson<BoardDefinition>(json);
  }
}

/// @nodoc
mixin BoardDefinitionMappable {
  String toJson() {
    return BoardDefinitionMapper.ensureInitialized()
        .encodeJson<BoardDefinition>(this as BoardDefinition);
  }

  Map<String, dynamic> toMap() {
    return BoardDefinitionMapper.ensureInitialized().encodeMap<BoardDefinition>(
      this as BoardDefinition,
    );
  }

  BoardDefinitionCopyWith<BoardDefinition, BoardDefinition, BoardDefinition>
  get copyWith =>
      _BoardDefinitionCopyWithImpl<BoardDefinition, BoardDefinition>(
        this as BoardDefinition,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoardDefinitionMapper.ensureInitialized().stringifyValue(
      this as BoardDefinition,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoardDefinitionMapper.ensureInitialized().equalsValue(
      this as BoardDefinition,
      other,
    );
  }

  @override
  int get hashCode {
    return BoardDefinitionMapper.ensureInitialized().hashValue(
      this as BoardDefinition,
    );
  }
}

/// @nodoc
extension BoardDefinitionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoardDefinition, $Out> {
  BoardDefinitionCopyWith<$R, BoardDefinition, $Out> get $asBoardDefinition =>
      $base.as((v, t, t2) => _BoardDefinitionCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class BoardDefinitionCopyWith<$R, $In extends BoardDefinition, $Out>
    implements VisualDefinitionCopyWith<$R, $In, $Out> {
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset;
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>? get size;
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get tiles;
  @override
  $R call({
    VectorDefinition? offset,
    VectorDefinition? size,
    String? texture,
    VectorDefinition? tiles,
  });
  BoardDefinitionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

/// @nodoc
class _BoardDefinitionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoardDefinition, $Out>
    implements BoardDefinitionCopyWith<$R, BoardDefinition, $Out> {
  _BoardDefinitionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoardDefinition> $mapper =
      BoardDefinitionMapper.ensureInitialized();
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get offset =>
      $value.offset.copyWith.$chain((v) => call(offset: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition>? get size =>
      $value.size?.copyWith.$chain((v) => call(size: v));
  @override
  VectorDefinitionCopyWith<$R, VectorDefinition, VectorDefinition> get tiles =>
      $value.tiles.copyWith.$chain((v) => call(tiles: v));
  @override
  $R call({
    VectorDefinition? offset,
    Object? size = $none,
    String? texture,
    VectorDefinition? tiles,
  }) => $apply(
    FieldCopyWithData({
      if (offset != null) #offset: offset,
      if (size != $none) #size: size,
      if (texture != null) #texture: texture,
      if (tiles != null) #tiles: tiles,
    }),
  );
  @override
  BoardDefinition $make(CopyWithData data) => BoardDefinition(
    offset: data.get(#offset, or: $value.offset),
    size: data.get(#size, or: $value.size),
    texture: data.get(#texture, or: $value.texture),
    tiles: data.get(#tiles, or: $value.tiles),
  );

  @override
  BoardDefinitionCopyWith<$R2, BoardDefinition, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoardDefinitionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

