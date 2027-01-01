import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flame/events.dart';
import 'package:flame/extensions.dart' show OffsetExtension;
import 'package:flame/text.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/gestures.dart' show PointerDownEvent, computeHitSlop;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/pages/game/waypoint.dart';
import 'package:setonix/pages/game/merge.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/card_layout.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/board/grid.dart';
import 'package:setonix/board/hand/item.dart';
import 'package:setonix/board/stack_layout.dart';
import 'package:setonix/helpers/secondary.dart';
import 'package:setonix/helpers/vector.dart';
import 'package:setonix/helpers/visualizer.dart';
import 'package:setonix_api/setonix_api.dart';

class GameCell extends PositionComponent
    with
        HasGameReference<BoardGame>,
        HoverCallbacks,
        TapCallbacks,
        SecondaryTapCallbacks,
        DetailsTapCallbacks,
        CollisionCallbacks,
        HandItemDropZone,
        FlameBlocListenable<WorldBloc, ClientWorldState> {
  late final NineTileBoxComponent _selectionComponent;
  TextElementComponent? _waypointComponent;
  late final BoardGrid grid;
  List<Effect>? _effects;
  bool _rendering = false;
  bool _needsRefresh = true;
  bool _hasMarkers = false;

  final VectorDefinition definition;
  Rect? exposedStrip;

  GameCell({required this.definition, super.size, super.position});

  @override
  bool containsLocalPoint(Vector2 point) =>
      (exposedStrip?.contains(point.toOffset()) ?? true) &&
      super.containsLocalPoint(point);

  bool get isCovered {
    final strip = exposedStrip;
    return strip != null &&
        (strip.width < width - 0.001 || strip.height < height - 0.001);
  }

  void _updateEffects(List<Effect> effects) {
    _effects = effects;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (!_hasMarkers && game.hints != null) {
      _hasMarkers = true;
      add(_CellMarkers(this, false));
      add(_CellMarkers(this, true));
    }
    final effects = _effects;
    if (effects != null) {
      _selectionComponent.removeWhere((e) => e is Effect);
      _selectionComponent.addAll(effects);
      _effects = null;
    }
    if (_needsRefresh && isMounted && !_rendering) {
      _needsRefresh = false;
      unawaited(_refreshTop());
    }
  }

  void _buildWaypointComponent(ClientWorldState state) {
    final visible = state.showWaypoints;
    _waypointComponent?.removeFromParent();
    _waypointComponent = null;
    if (!visible) {
      return;
    }
    final global = toGlobalDefinition(state);
    final globalWaypoints = state.info.waypoints
        .where((waypoint) => waypoint.position == global)
        .map<InlineTextNode>((e) => PlainTextNode(e.name))
        .toList();
    final teamWaypoints = state.world.getTeams().expand((name) {
      final team = state.info.teams[name];
      if (team == null) return Iterable<InlineTextNode>.empty();
      return team.waypoints
          .where((waypoint) => waypoint.position == global)
          .map<InlineTextNode>(
            (e) => CustomInlineTextNode(
              PlainTextNode(e.name),
              styleName: 'team-$name',
            ),
          );
    }).toList();
    if (globalWaypoints.isEmpty && teamWaypoints.isEmpty) {
      return;
    }
    final blocks = <BlockNode>[
      ParagraphNode.group(globalWaypoints),
      ParagraphNode.group(teamWaypoints),
    ];
    final document = DocumentRoot(blocks);
    final component = _waypointComponent = TextElementComponent.fromDocument(
      document: document,
      size: size,
      priority: 2,
      style: DocumentStyle(
        paragraph: BlockStyle(textAlign: TextAlign.center),
        customStyles: {
          for (final entry in state.world.getTeams())
            'team-$entry': InlineTextStyle(
              color:
                  state.info.teams[entry]?.color?.color ??
                  state.colorScheme.primary,
            ),
        },
        text: InlineTextStyle(
          shadows: [
            Shadow(
              color: Colors.black,
              offset: const Offset(0, 0),
              blurRadius: 2,
            ),
          ],
        ),
      ),
    );
    add(component);
  }

  @override
  void onLoad() {
    super.onLoad();
    grid = findParent<BoardGrid>()!;
    _selectionComponent = NineTileBoxComponent(
      nineTileBox: NineTileBox(game.selectionSprite, tileSize: 12),
      size: size,
      priority: 1,
    );
    add(_selectionComponent);
  }

  @override
  bool listenWhen(ClientWorldState previousState, ClientWorldState newState) {
    final definition = toDefinition();
    final cell = newState.table.cells[definition];
    return previousState.isCellSelected(definition) !=
            newState.isCellSelected(definition) ||
        previousState.tableName != newState.tableName ||
        previousState.table.cells[definition] != cell ||
        // A merged stack's span also depends on the neighboring cells.
        (cell?.merge is LayoutCellMergeStrategy &&
            !identical(previousState.table, newState.table)) ||
        previousState.id != newState.id ||
        previousState.info.teams != newState.info.teams ||
        previousState.teamMembers != newState.teamMembers ||
        previousState.colorScheme != newState.colorScheme ||
        previousState.showWaypoints != newState.showWaypoints;
  }

  bool get isSelected => isMounted && bloc.state.isCellSelected(toDefinition());

  PieceDrag? startPieceDrag(PointerDownEvent event) {
    final state = bloc.state;
    final from = toGlobalDefinition(state);
    final cell = state.table.cells[from.position];
    final controlled = game.hasMoveRules;
    final object = controlled
        ? cell?.objects.firstOrNull
        : cell?.objects.singleOrNull;
    if (object == null ||
        !game.canDrag(from.position, 0) ||
        (!controlled && object.hidden) ||
        cell?.merge != null ||
        !state.isCellVisible(from)) {
      return null;
    }
    final piece = children.whereType<_GameCellObjectComponent>().lastOrNull;
    if (piece == null || piece.isRemoving) return null;
    return PieceDrag._(this, piece, from, object, event);
  }

  bool moveFrom(VectorDefinition from, int index, {Vector2? drop}) {
    final state = bloc.state;
    final to = toDefinition();
    if (game.moveTarget(from, index, to) == null) return false;
    final cell = state.table.cells[from];
    if (cell == null || index < 0 || index >= cell.objects.length) return false;
    if (grid.layout == null &&
        cell.objects.length == 1 &&
        cell.merge == null &&
        state.table.cells[to]?.merge == null &&
        !cell.objects.first.hidden) {
      final source = grid.children.whereType<GameCell>().firstWhereOrNull(
        (c) => c.toDefinition() == from,
      );
      final piece = source?.children
          .whereType<_GameCellObjectComponent>()
          .firstOrNull;
      if (source != null && piece?.sprite != null) {
        game.preview = MovePreview._(source, this, piece!, game.hints);
      }
    }
    grid.rememberMove(from, to, drop);
    bloc.process(ObjectsMoved(state.tableName, [index], from, to));
    if (state.selectedCell != null) {
      if (state.switchCellOnMove) {
        bloc.process(CellSwitched(to));
      } else {
        bloc.process(HandChanged.hide());
      }
    }
    return true;
  }

  void _fadeIn() => _updateEffects([
    OpacityEffect.fadeIn(EffectController(duration: 0.1)),
    ColorEffect(
      bloc.state.colorScheme.primary,
      EffectController(duration: 0.1),
    ),
  ]);
  @override
  void onHoverEnter() {
    if (game.dragging != null &&
        game.hasMoveRules &&
        game.targetMarker(toDefinition()) == null) {
      return;
    }
    if (!isSelected) {
      _fadeIn();
    }
  }

  @override
  void onDragOver(HandItem handItem) => onHoverEnter();

  void _fadeOut() =>
      _updateEffects([OpacityEffect.fadeOut(EffectController(duration: 0.2))]);

  @override
  void onHoverExit() {
    if (!isSelected) {
      _fadeOut();
    }
  }

  @override
  void onHoverCancel() => onHoverExit();

  @override
  void onDragOverEnd(HandItem handItem) => onHoverExit();

  @override
  void onPrimaryTap() {
    final from = bloc.state.selectedCell;
    if (from != null && moveFrom(from, 0)) return;
    // A scripted table can keep the selection in its own markers instead
    // of opening the sandbox hand. The script still decides what a tap does.
    if (game.hints?.stacks != null) {
      final origin = game.scriptedSourceFor(definition);
      if (origin != null) grid.rememberMove(origin, definition, null);
    }
    if (isSelected) {
      bloc.process(HandChanged.hide());
    } else {
      bloc.process(CellSwitched(toDefinition()));
    }
  }

  VectorDefinition toDefinition() => definition;

  GlobalVectorDefinition toGlobalDefinition(ClientWorldState state) =>
      GlobalVectorDefinition.fromLocal(state.tableName, toDefinition());

  @override
  void onInitialState(ClientWorldState state) {
    _needsRefresh = true;
    if (game.hints != null || !state.isCellSelected(definition)) {
      _selectionComponent.opacity = 0;
    }
    _buildWaypointComponent(state);
  }

  bool isClaimed(ClientWorldState state) => state.info.teams.entries.any(
    (entry) => entry.value.claimedCells.contains(toGlobalDefinition(state)),
  );

  bool isAllowed(ClientWorldState state) => state.teamMembers.entries
      .where((entry) => entry.value.contains(state.id))
      .any(
        (entry) =>
            state.info.teams[entry.key]?.claimedCells.contains(
              toGlobalDefinition(state),
            ) ??
            false,
      );

  List<GameObject>? _currentObjects;
  CellMergeStrategy? _currentStrategy;
  BoardTile? _currentTile;
  int _currentTurns = 0;
  double _contentScale = 1;
  bool _currentVisible = true;

  double get _contentAngle => _currentTurns * math.pi / 2;

  // Only sprites rotate. Hit testing, markers and the selection frame share
  // the original axis-aligned cell even for a long merged hand.
  void _orient(SpriteComponent sprite) {
    if (_currentTurns == 0) return;
    final center = size / 2;
    final offset = sprite.position - center;
    offset.rotate(_contentAngle);
    sprite.position = center + offset * _contentScale;
    sprite.size *= _contentScale;
    sprite.angle = _contentAngle;
  }

  @override
  void onNewState(ClientWorldState state) {
    _needsRefresh = true;
    final selected = state.isCellSelected(toDefinition());
    final color = isClaimed(state)
        ? isAllowed(state)
              ? state.colorScheme.secondary
              : state.colorScheme.error
        : state.colorScheme.primary;
    if (selected && game.hints == null) {
      _updateEffects([
        OpacityEffect.fadeIn(EffectController(duration: 0.2)),
        ColorEffect(color, EffectController(duration: 0.2)),
      ]);
    } else {
      _updateEffects([
        OpacityEffect.fadeOut(EffectController(duration: 0.2)),
        ColorEffect(
          color,
          EffectController(duration: 0.2),
          opacityFrom: 1,
          opacityTo: 0,
        ),
      ]);
    }
    _buildWaypointComponent(state);
  }

  int? _currentSpan;

  Future<void> _refreshTop() async {
    // Sprite loading yields. Finish one projection before replacing it so an
    // older hand cannot append stale sprites after a more recent update.
    _rendering = true;
    try {
      await _updateTop();
    } finally {
      _rendering = false;
    }
  }

  Future<void> _updateTop() async {
    final state = bloc.state;
    final cellDefinition = toDefinition();
    final cell = state.table.cells[cellDefinition];
    final objects = cell?.objects ?? const [];
    final turns = cell?.quarterTurns ?? 0;
    final strategy = cell?.merge;
    final visible = state.isCellVisible(toGlobalDefinition(state));
    final tile = cell?.tiles.lastOrNull;

    if (strategy is MergedCellStrategy) {
      if (!size.isZero()) {
        _currentVisible = false;
        size = Vector2.zero();
        _selectionComponent.size = Vector2.zero();
        removeWhere((e) => e is _GameCellObjectComponent);
        removeWhere((e) => e is _GameCellTileComponent);
        _currentObjects = null;
        _currentStrategy = null;
        _currentSpan = null;
        _currentTile = null;
      }
      return;
    }

    int? newSpan;
    var origin = cellDefinition;
    if (strategy is LayoutCellMergeStrategy) {
      final bounds = state.table.mergeBounds(cellDefinition);
      origin = bounds.origin;
      newSpan = bounds.span;
      final s = grid.cellSize.clone();
      if (strategy.horizontal) {
        s.x *= newSpan;
      } else {
        s.y *= newSpan;
      }
      if (size != s) {
        size = s;
        _selectionComponent.size = s;
        priority = 100;
      }
    } else {
      if (size != grid.cellSize) {
        size = grid.cellSize;
        _selectionComponent.size = size;
        priority = 0;
      }
    }

    if (exposedStrip == null) {
      position.setValues(
        origin.x * grid.cellSize.x,
        origin.y * grid.cellSize.y,
      );
    }

    if (const ListEquality().equals(objects, _currentObjects) &&
        turns == _currentTurns &&
        strategy == _currentStrategy &&
        newSpan == _currentSpan &&
        visible == _currentVisible &&
        tile == _currentTile) {
      return;
    }
    final flipBack =
        grid.animateCards &&
            visible &&
            _currentObjects?.firstOrNull?.hidden == true &&
            objects.firstOrNull?.hidden == false
        ? children.whereType<_GameCellObjectComponent>().lastOrNull?.sprite
        : null;
    _currentObjects = objects;
    _currentStrategy = strategy;
    _currentSpan = newSpan;
    _currentVisible = visible;
    _currentTile = tile;
    _currentTurns = turns;
    // Fan the waste across the stock row, or down the stock column when
    // stacks run horizontally. Fit the rotated fan around the same pivot.
    final layout = exposedStrip == null ? null : grid.layout;
    final fanVertical = layout?.horizontal ?? false;
    final overhang = layout == null || objects.isEmpty
        ? 0.0
        : (objects.length - 1) * StackLayout.fanStep;
    final fanWidth = width + (fanVertical ? 0 : 2 * overhang * grid.cellSize.x);
    final fanHeight =
        height + (fanVertical ? 2 * overhang * grid.cellSize.y : 0);
    _contentScale = switch (turns) {
      0 => 1,
      2 => math.min(width / fanWidth, height / fanHeight),
      _ => math.min(width / fanHeight, height / fanWidth),
    };
    final paint = Paint()..isAntiAlias = false;

    removeWhere((e) => e is _GameCellTileComponent);

    for (var i = 0; i < (newSpan ?? 1); i++) {
      final current = strategy is LayoutCellMergeStrategy
          ? strategy.cellAt(cellDefinition, i)
          : cellDefinition;
      final targetTile = state.table.cells[current]?.tiles.lastOrNull;
      if (targetTile == null) continue;
      final component = _GameCellTileComponent(paint: paint, priority: -1);
      component.sprite =
          await state.assetManager.loadBoardSprite(
            targetTile.asset,
            targetTile.tile,
          ) ??
          game.blankSprite;
      component.size = grid.cellSize;
      final offset = (current - origin).toVector()..multiply(grid.cellSize);
      component.position = offset + grid.cellSize / 2;
      _orient(component);
      add(component);
    }
    removeWhere((e) => e is _GameCellObjectComponent);
    if (objects.isEmpty) return;

    final displayObjects = switch (strategy) {
      DistributeCellMergeStrategy(maxCards: final maxCards) => objects.take(
        maxCards,
      ),
      _ => strategy == null && layout == null ? [objects.first] : objects,
    }.toList();

    final vertical = strategy is LayoutCellMergeStrategy
        ? !strategy.horizontal
        : fanVertical;
    final extent = vertical ? height : width;
    final cardExtent = vertical ? grid.cellSize.y : grid.cellSize.x;
    final count = displayObjects.length;
    final positions = switch (strategy) {
      StackedCellMergeStrategy() => stackCardPositions(
        extent: extent,
        cardExtent: cardExtent,
        count: count,
        visiblePercentage: strategy.visiblePercentage,
        reverse: strategy.fromEnd,
      ),
      DistributeCellMergeStrategy() => distributeCardPositions(
        extent: extent,
        cardExtent: cardExtent,
        count: count,
        fillVariableSpace: strategy.fillVariableSpace,
        reverse: strategy.reverse,
      ),
      _ => null,
    };

    for (var i = count - 1; i >= 0; i--) {
      final center = positions?[i];
      // A manual stack may contain more cards than fit into the merged span.
      if (center != null &&
          (center < cardExtent / 2 - 0.001 ||
              center > extent - cardExtent / 2 + 0.001)) {
        continue;
      }
      final x = !vertical && center != null ? center : width / 2;
      final y = vertical && center != null ? center : height / 2;
      final object = displayObjects[i];
      final variation = object.hidden || !visible ? null : object.variation;
      final sprite =
          await state.assetManager.loadFigureSprite(object.asset, variation) ??
          game.blankSprite;
      final scale = math.min(
        grid.cellSize.x / sprite.srcSize.x,
        grid.cellSize.y / sprite.srcSize.y,
      );
      final spriteSize = sprite.srcSize * scale;

      // A merged hand or fan turns as one unit. Its exposed edges are
      // already in local coordinates. Separate tableau cells turn in place.
      final inTableau = i == 0 && layout != null;
      FigureEdge? edge;
      if (inTableau) {
        edge = layout.strategy.startEdge;
      } else if (i > 0) {
        final step = positions == null
            ? -StackLayout.fanStep * cardExtent
            : positions[i] - positions[i - 1];
        edge = exposedCardEdge(
          step: step,
          cardExtent: vertical ? spriteSize.y : spriteSize.x,
          vertical: vertical,
        );
      }
      final figure = edge != null && variation != null
          ? state.assetManager.getFigure(object.asset)
          : null;
      final component = _GameCellObjectComponent(
        patches: edge == null
            ? const []
            : figure?.stackArt?.patchesFor(
                    figure.variations[variation],
                    edge: edge,
                    quarterTurns: inTableau ? turns : 0,
                  ) ??
                  const [],
        inTableau: inTableau,
        paint: Paint()..isAntiAlias = false,
        priority: 1,
      );
      component.sprite = sprite;
      component.size = spriteSize;
      component.anchor = Anchor.center;
      final fanOffset = layout == null || positions != null
          ? 0.0
          : i * StackLayout.fanStep * cardExtent;
      component.position = Vector2(
        vertical ? x : x - fanOffset,
        vertical ? y - fanOffset : y,
      );
      _orient(component);
      if (i == 0 && visible && grid.animateCards) {
        final start = grid.takeOrigin(definition, object);
        if (start != null) {
          final end = component.position.clone();
          component.position += start - position;
          component.add(
            MoveEffect.to(
              end,
              EffectController(duration: 0.18, curve: Curves.easeOutCubic),
            ),
          );
        } else if (flipBack != null) {
          component.reveal(flipBack);
        }
      }
      add(component);
    }
  }

  bool anyRollable(ClientWorldState state) {
    final assetManager = state.assetManager;
    final global = toGlobalDefinition(state);
    final local = global.position;
    final cell = state.table.getCell(local);
    if (!state.isCellVisible(global)) return false;
    return cell.objects.any(
      (object) =>
          (assetManager.getFigure(object.asset)?.rollable ?? false) &&
          state.isCellVisible(global),
    );
  }

  @override
  void onContextMenu(Vector2 position) {
    if (game.hasMoveRules && !bloc.state.world.toolbar.editable) return;
    game.showContextMenu(
      contextMenuBuilder: (context, onClose) =>
          AdaptiveTextSelectionToolbar.buttonItems(
            buttonItems: [
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).toggleHide,
                onPressed: () {
                  bloc.process(CellHideChanged(toGlobalDefinition(bloc.state)));
                  onClose();
                },
              ),
              if (bloc.state.world.toolbar.editable &&
                  bloc.state.isCellVisible(toGlobalDefinition(bloc.state)))
                ContextMenuButtonItem(
                  label: AppLocalizations.of(context).rotateCellRight,
                  onPressed: () {
                    bloc.process(CellRotated(toGlobalDefinition(bloc.state)));
                    onClose();
                  },
                ),
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).shuffle,
                onPressed: () {
                  bloc.process(
                    ShuffleCellRequest(toGlobalDefinition(bloc.state)),
                  );
                  onClose();
                },
              ),
              if (anyRollable(bloc.state))
                ContextMenuButtonItem(
                  label: AppLocalizations.of(context).roll,
                  onPressed: () {
                    bloc.process(
                      CellRollRequest(toGlobalDefinition(bloc.state)),
                    );
                    onClose();
                  },
                ),
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).merge,
                onPressed: () {
                  onClose();
                  final table = bloc.state.table;
                  final strategy = table.cells[definition]?.merge;
                  showDialog(
                    context: context,
                    builder: (context) => BlocProvider.value(
                      value: bloc,
                      child: MergeDialog(
                        cell: toGlobalDefinition(bloc.state),
                        initialStrategy: strategy is LayoutCellMergeStrategy
                            ? strategy
                            : null,
                        initialSpan: table.mergeBounds(definition).span,
                      ),
                    ),
                  );
                },
              ),
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).remove,
                onPressed: () {
                  bloc.process(ObjectsRemoved(toGlobalDefinition(bloc.state)));
                  onClose();
                },
              ),
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).addWaypoint,
                onPressed: () {
                  onClose();
                  showDialog(
                    context: context,
                    builder: (context) => BlocProvider.value(
                      value: bloc,
                      child: WaypointDialog(
                        position: toGlobalDefinition(bloc.state),
                      ),
                    ),
                  );
                },
              ),
              ContextMenuButtonItem(
                label: AppLocalizations.of(context).teams,
                onPressed: () {
                  onClose();
                  showLeapBottomSheet(
                    context: context,
                    titleBuilder: (context) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(AppLocalizations.of(context).teams),
                        Text(
                          toDefinition().toDisplayString(),
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ),
                    childrenBuilder: (context) => [
                      BlocBuilder<WorldBloc, ClientWorldState>(
                        bloc: bloc,
                        buildWhen: (previous, current) =>
                            previous.info.teams != current.info.teams,
                        builder: (context, state) {
                          final teams = state.info.teams.entries.toList();
                          if (teams.isEmpty) {
                            return Center(
                              child: Text(AppLocalizations.of(context).noTeams),
                            );
                          }
                          final anyClaimed = teams.any(
                            (entry) => entry.value.claimedCells.contains(
                              toGlobalDefinition(state),
                            ),
                          );
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                anyClaimed
                                    ? AppLocalizations.of(context).claimedCell
                                    : AppLocalizations.of(context).publicCell,
                              ),
                              ...teams.map((entry) {
                                final selected = entry.value.claimedCells
                                    .contains(toGlobalDefinition(state));
                                return ListTile(
                                  title: Text(entry.key),
                                  leading: ColorButton(
                                    color:
                                        entry.value.color?.color ??
                                        Colors.transparent,
                                    size: 24,
                                  ),
                                  selected: selected,
                                  onTap: () => bloc.process(
                                    TeamChanged(
                                      entry.key,
                                      entry.value.copyWith(
                                        claimedCells: selected
                                            ? entry.value.claimedCells
                                                  .difference({
                                                    toGlobalDefinition(state),
                                                  })
                                            : entry.value.claimedCells.union({
                                                toGlobalDefinition(state),
                                              }),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ],
            anchors: TextSelectionToolbarAnchors(
              primaryAnchor: position.toOffset(),
            ),
          ),
    );
  }
}

/// Hold a local drop until both sprites have caught up with the host's cells.
/// A rejected or interrupted move must never block the next interaction.
class MovePreview {
  final GameCell _source, _target;
  final Sprite sprite;
  final Vector2 size;
  final BoardHints? _hints;
  double _time = 0;

  MovePreview._(this._source, this._target, SpriteComponent piece, this._hints)
    : sprite = piece.sprite!,
      size = piece.size / _source._contentScale;

  VectorDefinition get to => _target.toDefinition();
  VectorDefinition get from => _source.toDefinition();

  // The next turn can already be playable while the old sprites are loading.
  bool get awaitingUpdate => _hints == _source.game.hints;

  bool finished(double dt) {
    _time += dt;
    if (_time >= 2 || !_source.isMounted || !_target.isMounted) return true;
    if (_source._needsRefresh ||
        _target._needsRefresh ||
        _source._rendering ||
        _target._rendering) {
      return false;
    }
    return !awaitingUpdate ||
        (_source._currentObjects?.isEmpty == true &&
            _target._currentObjects?.isNotEmpty == true);
  }
}

/// A separate pass on each side of the pieces keeps a fill below a figure
/// while rings and icons can still appear above it.
class _CellMarkers extends Component {
  final GameCell cell;
  final bool foreground;

  _CellMarkers(this.cell, this.foreground)
    : super(priority: foreground ? 3 : 0);

  @override
  void render(Canvas canvas) {
    final game = cell.game;
    final hints = game.hints;
    if (hints == null || cell.size.isZero()) return;
    final position = cell.toDefinition();
    void paint(String? key) {
      if (key == null) return;
      game.markers.paint(
        canvas,
        cell.size.toSize(),
        key,
        foreground: foreground,
        highContrast: game.settingsCubit.state.highContrast,
      );
    }

    paint(game.hintMarker(position));
    if (game.preview == null &&
        (game.dragging?.$1 ?? game.bloc.state.selectedCell) == position) {
      paint('selection');
    }
    paint(game.targetMarker(position));
    final pending = game.preview;
    if (foreground && pending != null && pending.to == position) {
      canvas.save();
      canvas.translate(cell.width / 2, cell.height / 2);
      canvas.rotate(cell._contentAngle);
      canvas.scale(cell._contentScale);
      pending.sprite.render(canvas, size: pending.size, anchor: Anchor.center);
      canvas.restore();
    }
  }
}

/// A local preview only. The normal move event commits the drop, if allowed.
class PieceDrag {
  final GameCell _source;
  final _GameCellObjectComponent _piece;
  final GlobalVectorDefinition _from;
  final GameObject _object;
  final PointerDownEvent _down;
  GameCell? _target;
  bool _moving = false;
  PositionComponent? _ghost;
  final List<SpriteComponent> _lifted = [];
  late final Vector2 _grab;
  final BoardHints? _hints;

  PieceDrag._(this._source, this._piece, this._from, this._object, this._down)
    : _hints = _source.game.hints;

  int get pointer => _down.pointer;
  bool get isCurrent =>
      _piece.isMounted &&
      _from.table == _source.bloc.state.tableName &&
      _hints == _source.game.hints;

  // Use tap slop, since a whole cell on a phone can be smaller than pan slop.
  bool accepts(int id, Offset point) =>
      id == pointer &&
      (_moving ||
          (point - _down.localPosition).distance >
              computeHitSlop(_down.kind, null));

  void _lift() {
    final layout = _source.grid.layout;
    final origin = _source.position;
    final start = _from.position;
    final ghost = _ghost = PositionComponent(priority: 10000);
    _grab = layout == null
        ? _source.size / 2
        : _source.game.camera.globalToLocal(_down.localPosition.toVector2()) -
              origin;
    void lift(GameCell cell, _GameCellObjectComponent piece) {
      _lifted.add(piece);
      ghost.add(
        _GameCellObjectComponent.drag(
          piece,
          cell.position - origin + piece.position,
          covered: cell.isCovered,
        ),
      );
      piece.opacity = 0.35;
    }

    lift(_source, _piece);
    if (layout != null &&
        layout.strategy.spacing == null &&
        start.y >= layout.firstRow &&
        start.y <= layout.lastRow) {
      final rest = _source.grid.children.whereType<GameCell>().where(
        (cell) =>
            cell.definition.x == start.x &&
            cell.definition.y > start.y &&
            cell.definition.y <= layout.lastRow &&
            !cell.isRemoving,
      );
      for (final cell in rest) {
        final piece = cell.children
            .whereType<_GameCellObjectComponent>()
            .lastOrNull;
        if (piece != null) lift(cell, piece);
      }
    }
    _source.grid.add(ghost);
  }

  void move(Vector2 point, GameCell? target) {
    if (!_piece.isMounted) return;
    if (!_moving) {
      _moving = true;
      if (_hints?.moves != null) {
        _source.game.dragging = (_from.position, 0);
        _lift();
      } else {
        _source.priority = 101;
      }
    }
    final local = _source.game.camera.globalToLocal(point);
    if (_ghost != null) {
      _ghost!.position = local - _grab;
    } else {
      _piece.position = local - _source.position;
    }
    if (_target == target) return;
    _target?.onHoverExit();
    _target = target;
    _target?.onHoverEnter();
  }

  void finish([GameCell? target]) {
    if (!_moving) return;
    _target?.onHoverExit();
    if (_ghost != null) {
      _ghost!.removeFromParent();
      _source.game.dragging = null;
      for (final piece in _lifted) {
        piece.opacity = 1;
      }
    } else {
      _source.priority = 0;
      _piece.position = _source.size / 2;
    }
    if (target == null || target == _source || !isCurrent) return;
    final state = _source.bloc.state;
    final cell = state.table.cells[_from.position];
    if (cell?.objects.firstOrNull != _object ||
        cell?.merge != null ||
        !state.isCellVisible(_from)) {
      return;
    }
    if (_hints?.moves != null) {
      target.moveFrom(_from.position, 0, drop: _ghost?.position);
      return;
    }
    if (cell?.objects.length != 1) return;
    _source.bloc.process(
      ObjectsMoved(_from.table, [0], _from.position, target.toDefinition()),
    );
  }
}

class _GameCellObjectComponent extends SpriteComponent {
  final List<FigurePatch> patches;
  final bool inTableau;

  _GameCellObjectComponent({
    required this.patches,
    required this.inTableau,
    super.paint,
    super.priority,
  });

  // The lifted run has the same overlap as the source, but is no longer
  // parented by cells that can tell us which cards are covered.
  _GameCellObjectComponent.drag(
    _GameCellObjectComponent source,
    Vector2 position, {
    required bool covered,
  }) : patches = covered ? source.patches : const [],
       inTableau = false,
       super(
         sprite: source.sprite,
         size: source.size,
         position: position,
         angle: source.angle,
         anchor: Anchor.center,
         paint: Paint()..isAntiAlias = false,
       );

  Sprite? _face;
  double _flip = 1;

  void reveal(Sprite back) {
    _flip = 0;
    _face = sprite;
    sprite = back;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_flip >= 1) return;
    _flip = math.min(1, _flip + dt / 0.22);
    scale.x = math.max(0.01, math.cos(math.pi * _flip).abs());
    if (_flip >= 0.5 && _face != null) {
      sprite = _face;
      _face = null;
    }
  }

  // All patch coordinates belong to this face, relative to its own region
  // in the sprite sheet. Packs without stack art keep their original art.
  void _renderPatches(Canvas canvas, Sprite face) {
    final origin = face.srcPosition.toOffset();
    canvas.save();
    canvas.scale(width / face.srcSize.x, height / face.srcSize.y);
    for (final patch in patches) {
      canvas.drawImageRect(
        face.image,
        Rect.fromLTWH(
          origin.dx + patch.source.x,
          origin.dy + patch.source.y,
          patch.sourceSize.x.toDouble(),
          patch.sourceSize.y.toDouble(),
        ),
        Rect.fromLTWH(
          patch.offset.x.toDouble(),
          patch.offset.y.toDouble(),
          patch.size.x.toDouble(),
          patch.size.y.toDouble(),
        ),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  void render(Canvas canvas) {
    final cell = parent;
    if (cell is GameCell) {
      final pending = cell.game.preview;
      if (pending != null &&
          (pending.from == cell.toDefinition() ||
              pending.to == cell.toDefinition())) {
        return;
      }
    }
    super.render(canvas);
    if (_face == null &&
        patches.isNotEmpty &&
        sprite != null &&
        (!inTableau || (cell is GameCell && cell.isCovered))) {
      _renderPatches(canvas, sprite!);
    }
  }
}

class _GameCellTileComponent extends SpriteComponent {
  _GameCellTileComponent({super.paint, super.priority})
    : super(anchor: Anchor.center);
}
