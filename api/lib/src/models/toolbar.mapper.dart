// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'toolbar.dart';

/// @nodoc
class GameToolbarMapper extends ClassMapperBase<GameToolbar> {
  GameToolbarMapper._();

  static GameToolbarMapper? _instance;
  static GameToolbarMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = GameToolbarMapper._());
      ToolbarActionMapper.ensureInitialized();
      BoardHintsMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'GameToolbar';

  static bool _$editable(GameToolbar v) => v.editable;
  static const Field<GameToolbar, bool> _f$editable = Field(
    'editable',
    _$editable,
    opt: true,
    def: true,
  );
  static List<ToolbarAction> _$actions(GameToolbar v) => v.actions;
  static const Field<GameToolbar, List<ToolbarAction>> _f$actions = Field(
    'actions',
    _$actions,
    opt: true,
    def: const [],
  );
  static BoardHints? _$boardHints(GameToolbar v) => v.boardHints;
  static const Field<GameToolbar, BoardHints> _f$boardHints = Field(
    'boardHints',
    _$boardHints,
    opt: true,
  );

  @override
  final MappableFields<GameToolbar> fields = const {
    #editable: _f$editable,
    #actions: _f$actions,
    #boardHints: _f$boardHints,
  };

  static GameToolbar _instantiate(DecodingData data) {
    return GameToolbar(
      editable: data.dec(_f$editable),
      actions: data.dec(_f$actions),
      boardHints: data.dec(_f$boardHints),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static GameToolbar fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<GameToolbar>(map);
  }

  static GameToolbar fromJson(String json) {
    return ensureInitialized().decodeJson<GameToolbar>(json);
  }
}

/// @nodoc
mixin GameToolbarMappable {
  String toJson() {
    return GameToolbarMapper.ensureInitialized().encodeJson<GameToolbar>(
      this as GameToolbar,
    );
  }

  Map<String, dynamic> toMap() {
    return GameToolbarMapper.ensureInitialized().encodeMap<GameToolbar>(
      this as GameToolbar,
    );
  }

  GameToolbarCopyWith<GameToolbar, GameToolbar, GameToolbar> get copyWith =>
      _GameToolbarCopyWithImpl<GameToolbar, GameToolbar>(
        this as GameToolbar,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return GameToolbarMapper.ensureInitialized().stringifyValue(
      this as GameToolbar,
    );
  }

  @override
  bool operator ==(Object other) {
    return GameToolbarMapper.ensureInitialized().equalsValue(
      this as GameToolbar,
      other,
    );
  }

  @override
  int get hashCode {
    return GameToolbarMapper.ensureInitialized().hashValue(this as GameToolbar);
  }
}

/// @nodoc
extension GameToolbarValueCopy<$R, $Out>
    on ObjectCopyWith<$R, GameToolbar, $Out> {
  GameToolbarCopyWith<$R, GameToolbar, $Out> get $asGameToolbar =>
      $base.as((v, t, t2) => _GameToolbarCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class GameToolbarCopyWith<$R, $In extends GameToolbar, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<
    $R,
    ToolbarAction,
    ToolbarActionCopyWith<$R, ToolbarAction, ToolbarAction>
  >
  get actions;
  BoardHintsCopyWith<$R, BoardHints, BoardHints>? get boardHints;
  $R call({
    bool? editable,
    List<ToolbarAction>? actions,
    BoardHints? boardHints,
  });
  GameToolbarCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _GameToolbarCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, GameToolbar, $Out>
    implements GameToolbarCopyWith<$R, GameToolbar, $Out> {
  _GameToolbarCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<GameToolbar> $mapper =
      GameToolbarMapper.ensureInitialized();
  @override
  ListCopyWith<
    $R,
    ToolbarAction,
    ToolbarActionCopyWith<$R, ToolbarAction, ToolbarAction>
  >
  get actions => ListCopyWith(
    $value.actions,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(actions: v),
  );
  @override
  BoardHintsCopyWith<$R, BoardHints, BoardHints>? get boardHints =>
      $value.boardHints?.copyWith.$chain((v) => call(boardHints: v));
  @override
  $R call({
    bool? editable,
    List<ToolbarAction>? actions,
    Object? boardHints = $none,
  }) => $apply(
    FieldCopyWithData({
      if (editable != null) #editable: editable,
      if (actions != null) #actions: actions,
      if (boardHints != $none) #boardHints: boardHints,
    }),
  );
  @override
  GameToolbar $make(CopyWithData data) => GameToolbar(
    editable: data.get(#editable, or: $value.editable),
    actions: data.get(#actions, or: $value.actions),
    boardHints: data.get(#boardHints, or: $value.boardHints),
  );

  @override
  GameToolbarCopyWith<$R2, GameToolbar, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _GameToolbarCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class ToolbarActionMapper extends ClassMapperBase<ToolbarAction> {
  ToolbarActionMapper._();

  static ToolbarActionMapper? _instance;
  static ToolbarActionMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ToolbarActionMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ToolbarAction';

  static String _$id(ToolbarAction v) => v.id;
  static const Field<ToolbarAction, String> _f$id = Field('id', _$id);
  static String _$label(ToolbarAction v) => v.label;
  static const Field<ToolbarAction, String> _f$label = Field('label', _$label);
  static bool _$enabled(ToolbarAction v) => v.enabled;
  static const Field<ToolbarAction, bool> _f$enabled = Field(
    'enabled',
    _$enabled,
    opt: true,
    def: true,
  );
  static bool _$showInToolbar(ToolbarAction v) => v.showInToolbar;
  static const Field<ToolbarAction, bool> _f$showInToolbar = Field(
    'showInToolbar',
    _$showInToolbar,
    opt: true,
    def: true,
  );

  @override
  final MappableFields<ToolbarAction> fields = const {
    #id: _f$id,
    #label: _f$label,
    #enabled: _f$enabled,
    #showInToolbar: _f$showInToolbar,
  };

  static ToolbarAction _instantiate(DecodingData data) {
    return ToolbarAction(
      id: data.dec(_f$id),
      label: data.dec(_f$label),
      enabled: data.dec(_f$enabled),
      showInToolbar: data.dec(_f$showInToolbar),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ToolbarAction fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ToolbarAction>(map);
  }

  static ToolbarAction fromJson(String json) {
    return ensureInitialized().decodeJson<ToolbarAction>(json);
  }
}

/// @nodoc
mixin ToolbarActionMappable {
  String toJson() {
    return ToolbarActionMapper.ensureInitialized().encodeJson<ToolbarAction>(
      this as ToolbarAction,
    );
  }

  Map<String, dynamic> toMap() {
    return ToolbarActionMapper.ensureInitialized().encodeMap<ToolbarAction>(
      this as ToolbarAction,
    );
  }

  ToolbarActionCopyWith<ToolbarAction, ToolbarAction, ToolbarAction>
  get copyWith => _ToolbarActionCopyWithImpl<ToolbarAction, ToolbarAction>(
    this as ToolbarAction,
    $identity,
    $identity,
  );
  @override
  String toString() {
    return ToolbarActionMapper.ensureInitialized().stringifyValue(
      this as ToolbarAction,
    );
  }

  @override
  bool operator ==(Object other) {
    return ToolbarActionMapper.ensureInitialized().equalsValue(
      this as ToolbarAction,
      other,
    );
  }

  @override
  int get hashCode {
    return ToolbarActionMapper.ensureInitialized().hashValue(
      this as ToolbarAction,
    );
  }
}

/// @nodoc
extension ToolbarActionValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ToolbarAction, $Out> {
  ToolbarActionCopyWith<$R, ToolbarAction, $Out> get $asToolbarAction =>
      $base.as((v, t, t2) => _ToolbarActionCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class ToolbarActionCopyWith<$R, $In extends ToolbarAction, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({String? id, String? label, bool? enabled, bool? showInToolbar});
  ToolbarActionCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _ToolbarActionCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ToolbarAction, $Out>
    implements ToolbarActionCopyWith<$R, ToolbarAction, $Out> {
  _ToolbarActionCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ToolbarAction> $mapper =
      ToolbarActionMapper.ensureInitialized();
  @override
  $R call({String? id, String? label, bool? enabled, bool? showInToolbar}) =>
      $apply(
        FieldCopyWithData({
          if (id != null) #id: id,
          if (label != null) #label: label,
          if (enabled != null) #enabled: enabled,
          if (showInToolbar != null) #showInToolbar: showInToolbar,
        }),
      );
  @override
  ToolbarAction $make(CopyWithData data) => ToolbarAction(
    id: data.get(#id, or: $value.id),
    label: data.get(#label, or: $value.label),
    enabled: data.get(#enabled, or: $value.enabled),
    showInToolbar: data.get(#showInToolbar, or: $value.showInToolbar),
  );

  @override
  ToolbarActionCopyWith<$R2, ToolbarAction, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ToolbarActionCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

/// @nodoc
class BoardHintsMapper extends ClassMapperBase<BoardHints> {
  BoardHintsMapper._();

  static BoardHintsMapper? _instance;
  static BoardHintsMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = BoardHintsMapper._());
      GameTableMapper.ensureInitialized();
      StackedCellMergeStrategyMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'BoardHints';

  static String _$table(BoardHints v) => v.table;
  static const Field<BoardHints, String> _f$table = Field(
    'table',
    _$table,
    opt: true,
    def: '',
  );
  static List<String> _$names(BoardHints v) => v.names;
  static const Field<BoardHints, List<String>> _f$names = Field(
    'names',
    _$names,
    opt: true,
    def: const [],
  );
  static GameTable? _$view(BoardHints v) => v.view;
  static const Field<BoardHints, GameTable> _f$view = Field(
    'view',
    _$view,
    opt: true,
  );
  static StackedCellMergeStrategy? _$stacks(BoardHints v) => v.stacks;
  static const Field<BoardHints, StackedCellMergeStrategy> _f$stacks = Field(
    'stacks',
    _$stacks,
    opt: true,
  );
  static List<List<int>>? _$moves(BoardHints v) => v.moves;
  static const Field<BoardHints, List<List<int>>> _f$moves = Field(
    'moves',
    _$moves,
    opt: true,
  );
  static List<int> _$markers(BoardHints v) => v.markers;
  static const Field<BoardHints, List<int>> _f$markers = Field(
    'markers',
    _$markers,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<BoardHints> fields = const {
    #table: _f$table,
    #names: _f$names,
    #view: _f$view,
    #stacks: _f$stacks,
    #moves: _f$moves,
    #markers: _f$markers,
  };
  @override
  final bool ignoreNull = true;

  static BoardHints _instantiate(DecodingData data) {
    return BoardHints(
      table: data.dec(_f$table),
      names: data.dec(_f$names),
      view: data.dec(_f$view),
      stacks: data.dec(_f$stacks),
      moves: data.dec(_f$moves),
      markers: data.dec(_f$markers),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static BoardHints fromMap(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<BoardHints>(map);
  }

  static BoardHints fromJson(String json) {
    return ensureInitialized().decodeJson<BoardHints>(json);
  }
}

/// @nodoc
mixin BoardHintsMappable {
  String toJson() {
    return BoardHintsMapper.ensureInitialized().encodeJson<BoardHints>(
      this as BoardHints,
    );
  }

  Map<String, dynamic> toMap() {
    return BoardHintsMapper.ensureInitialized().encodeMap<BoardHints>(
      this as BoardHints,
    );
  }

  BoardHintsCopyWith<BoardHints, BoardHints, BoardHints> get copyWith =>
      _BoardHintsCopyWithImpl<BoardHints, BoardHints>(
        this as BoardHints,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return BoardHintsMapper.ensureInitialized().stringifyValue(
      this as BoardHints,
    );
  }

  @override
  bool operator ==(Object other) {
    return BoardHintsMapper.ensureInitialized().equalsValue(
      this as BoardHints,
      other,
    );
  }

  @override
  int get hashCode {
    return BoardHintsMapper.ensureInitialized().hashValue(this as BoardHints);
  }
}

/// @nodoc
extension BoardHintsValueCopy<$R, $Out>
    on ObjectCopyWith<$R, BoardHints, $Out> {
  BoardHintsCopyWith<$R, BoardHints, $Out> get $asBoardHints =>
      $base.as((v, t, t2) => _BoardHintsCopyWithImpl<$R, $Out>(v, t, t2));
}

/// @nodoc
abstract class BoardHintsCopyWith<$R, $In extends BoardHints, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get names;
  GameTableCopyWith<$R, GameTable, GameTable>? get view;
  StackedCellMergeStrategyCopyWith<
    $R,
    StackedCellMergeStrategy,
    StackedCellMergeStrategy
  >?
  get stacks;
  ListCopyWith<$R, List<int>, ObjectCopyWith<$R, List<int>, List<int>>>?
  get moves;
  ListCopyWith<$R, int, ObjectCopyWith<$R, int, int>> get markers;
  $R call({
    String? table,
    List<String>? names,
    GameTable? view,
    StackedCellMergeStrategy? stacks,
    List<List<int>>? moves,
    List<int>? markers,
  });
  BoardHintsCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(Then<$Out2, $R2> t);
}

/// @nodoc
class _BoardHintsCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, BoardHints, $Out>
    implements BoardHintsCopyWith<$R, BoardHints, $Out> {
  _BoardHintsCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<BoardHints> $mapper =
      BoardHintsMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>> get names =>
      ListCopyWith(
        $value.names,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(names: v),
      );
  @override
  GameTableCopyWith<$R, GameTable, GameTable>? get view =>
      $value.view?.copyWith.$chain((v) => call(view: v));
  @override
  StackedCellMergeStrategyCopyWith<
    $R,
    StackedCellMergeStrategy,
    StackedCellMergeStrategy
  >?
  get stacks => $value.stacks?.copyWith.$chain((v) => call(stacks: v));
  @override
  ListCopyWith<$R, List<int>, ObjectCopyWith<$R, List<int>, List<int>>>?
  get moves => $value.moves != null
      ? ListCopyWith(
          $value.moves!,
          (v, t) => ObjectCopyWith(v, $identity, t),
          (v) => call(moves: v),
        )
      : null;
  @override
  ListCopyWith<$R, int, ObjectCopyWith<$R, int, int>> get markers =>
      ListCopyWith(
        $value.markers,
        (v, t) => ObjectCopyWith(v, $identity, t),
        (v) => call(markers: v),
      );
  @override
  $R call({
    String? table,
    List<String>? names,
    Object? view = $none,
    Object? stacks = $none,
    Object? moves = $none,
    List<int>? markers,
  }) => $apply(
    FieldCopyWithData({
      if (table != null) #table: table,
      if (names != null) #names: names,
      if (view != $none) #view: view,
      if (stacks != $none) #stacks: stacks,
      if (moves != $none) #moves: moves,
      if (markers != null) #markers: markers,
    }),
  );
  @override
  BoardHints $make(CopyWithData data) => BoardHints(
    table: data.get(#table, or: $value.table),
    names: data.get(#names, or: $value.names),
    view: data.get(#view, or: $value.view),
    stacks: data.get(#stacks, or: $value.stacks),
    moves: data.get(#moves, or: $value.moves),
    markers: data.get(#markers, or: $value.markers),
  );

  @override
  BoardHintsCopyWith<$R2, BoardHints, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _BoardHintsCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

