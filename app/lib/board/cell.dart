import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flame/events.dart';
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

  GameCell({super.size, super.position});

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
    final piece = children.whereType<_GameCellObjectComponent>().singleOrNull;
    if (piece == null || piece.isRemoving) return null;
    return PieceDrag._(this, piece, from, object, event);
  }

  bool moveFrom(VectorDefinition from, int index) {
    final state = bloc.state;
    final to = toDefinition();
    if (game.moveTarget(from, index, to) == null) return false;
    final cell = state.table.cells[from];
    if (cell == null || index < 0 || index >= cell.objects.length) return false;
    if (cell.objects.length == 1 &&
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
  void onDragOverEnd(HandItem handItem) {
    if (!isSelected) {
      _fadeOut();
    }
  }

  @override
  void onPrimaryTap() {
    final from = bloc.state.selectedCell;
    if (from != null && moveFrom(from, 0)) return;
    if (isSelected) {
      bloc.process(HandChanged.hide());
    } else {
      bloc.process(CellSwitched(toDefinition()));
    }
  }

  late final _definition = (position.clone()..divide(grid.cellSize))
      .toDefinition();
  VectorDefinition toDefinition() => _definition;

  GlobalVectorDefinition toGlobalDefinition(ClientWorldState state) =>
      GlobalVectorDefinition.fromLocal(state.tableName, toDefinition());

  @override
  void onInitialState(ClientWorldState state) {
    _needsRefresh = true;
    if (state.selectedCell != toDefinition()) _selectionComponent.opacity = 0;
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
  bool _currentVisible = true;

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
    if (strategy is LayoutCellMergeStrategy) {
      final direction = strategy is StackedCellMergeStrategy
          ? strategy.direction
          : (strategy as DistributeCellMergeStrategy).direction;
      final span = state.calculateLocalSpan(cellDefinition, direction);
      newSpan = span;
      final s = grid.cellSize.clone();
      if (direction == CellMergeDirection.horizontal) {
        s.x *= span;
      } else {
        s.y *= span;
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

    if (const ListEquality().equals(objects, _currentObjects) &&
        strategy == _currentStrategy &&
        newSpan == _currentSpan &&
        visible == _currentVisible &&
        tile == _currentTile) {
      return;
    }
    _currentObjects = objects;
    _currentStrategy = strategy;
    _currentSpan = newSpan;
    _currentVisible = visible;
    _currentTile = tile;
    final paint = Paint()..isAntiAlias = false;

    removeWhere((e) => e is _GameCellTileComponent);

    if (newSpan != null && newSpan > 1 && strategy is LayoutCellMergeStrategy) {
      final direction = strategy.direction;
      var current = cellDefinition;
      for (var i = 0; i < newSpan; i++) {
        if (i > 0) {
          current = direction == CellMergeDirection.horizontal
              ? VectorDefinition(current.x + 1, current.y)
              : VectorDefinition(current.x, current.y + 1);
        }

        final targetCell = state.table.cells[current];
        final targetTile = targetCell?.tiles.lastOrNull;

        if (targetTile != null) {
          final component = _GameCellTileComponent(paint: paint, priority: -1);
          component.sprite =
              await state.assetManager.loadBoardSprite(
                targetTile.asset,
                targetTile.tile,
              ) ??
              game.blankSprite;
          component.size = grid.cellSize;

          double tx = 0;
          double ty = 0;
          if (direction == CellMergeDirection.horizontal) {
            tx = i * grid.cellSize.x;
          } else {
            ty = i * grid.cellSize.y;
          }
          component.position = Vector2(tx, ty);
          add(component);
        }
      }
    } else if (tile != null) {
      final component = _GameCellTileComponent(paint: paint, priority: -1);
      component.sprite =
          await state.assetManager.loadBoardSprite(tile.asset, tile.tile) ??
          game.blankSprite;
      component.size = grid.cellSize;
      component.position = Vector2.zero();
      add(component);
    } else {
      // Clear if no tile
    }
    removeWhere((e) => e is _GameCellObjectComponent);
    if (objects.isEmpty) return;

    var displayObjects = switch (strategy) {
      DistributeCellMergeStrategy(maxCards: final maxCards) => objects.take(
        maxCards,
      ),
      _ => strategy == null ? [objects.first] : objects,
    }.toList();

    final bool reverse;
    final CellMergeDirection? direction;
    if (strategy is LayoutCellMergeStrategy) {
      reverse = strategy.reverse;
      direction = strategy.direction;
    } else {
      reverse = false;
      direction = null;
    }

    final renderObjects = displayObjects
        .asMap()
        .entries
        .toList()
        .reversed
        .toList();
    final cellRect = size.toRect();

    for (final entry in renderObjects) {
      final i = entry.key;
      final object = entry.value;

      final double x, y;
      switch (strategy) {
        case StackedCellMergeStrategy(
          visiblePercentage: final visiblePercentage,
        ):
          final offsetStep = visiblePercentage / 100.0;
          final count = displayObjects.length;

          if (direction == CellMergeDirection.vertical) {
            x = size.x / 2;
            if (!reverse) {
              final startY = grid.cellSize.y / 2;
              y = startY + i * offsetStep * grid.cellSize.y;
            } else {
              final startY = size.y - grid.cellSize.y / 2;
              y = startY - (count - 1 - i) * offsetStep * grid.cellSize.y;
            }
          } else {
            y = size.y / 2;
            if (!reverse) {
              final startX = grid.cellSize.x / 2;
              x = startX + i * offsetStep * grid.cellSize.x;
            } else {
              final startX = size.x - grid.cellSize.x / 2;
              x = startX - (count - 1 - i) * offsetStep * grid.cellSize.x;
            }
          }
        case DistributeCellMergeStrategy(
          fillVariableSpace: final fillVariableSpace,
        ):
          final vertical = direction == CellMergeDirection.vertical;
          final positions = distributeCardPositions(
            extent: vertical ? size.y : size.x,
            cardExtent: vertical ? grid.cellSize.y : grid.cellSize.x,
            count: displayObjects.length,
            fillVariableSpace: fillVariableSpace,
            reverse: reverse,
          );
          x = vertical ? size.x / 2 : positions[i];
          y = vertical ? positions[i] : size.y / 2;
        default:
          x = size.x / 2;
          y = size.y / 2;
      }

      final cRect = Rect.fromCenter(
        center: Offset(x, y),
        width: grid.cellSize.x,
        height: grid.cellSize.y,
      );

      // Relaxed check to handle floating point precision
      final bounds = cellRect.inflate(1);
      if (bounds.contains(cRect.topLeft) &&
          bounds.contains(cRect.bottomRight)) {
        // A dragged piece fades independently of the tile beneath it.
        final component = _GameCellObjectComponent(
          paint: Paint()..isAntiAlias = false,
          priority: 1,
        );
        final sprite =
            await state.assetManager.loadFigureSprite(
              object.asset,
              object.hidden || !visible ? null : object.variation,
            ) ??
            game.blankSprite;
        component.sprite = sprite;

        final scale =
            (grid.cellSize.x / sprite.srcSize.x) <
                (grid.cellSize.y / sprite.srcSize.y)
            ? (grid.cellSize.x / sprite.srcSize.x)
            : (grid.cellSize.y / sprite.srcSize.y);
        component.size = sprite.srcSize * scale;
        component.anchor = Anchor.center;
        component.position = Vector2(x, y);
        add(component);
      } else {
        // Optimization: Break if we are moving away from bounds
        bool decreasing = true;
        if (strategy is LayoutCellMergeStrategy && reverse) {
          decreasing = false;
        }

        if (decreasing) {
          if (direction == CellMergeDirection.horizontal) {
            if (cRect.right < bounds.left) break;
          } else {
            if (cRect.bottom < bounds.top) break;
          }
        } else {
          if (direction == CellMergeDirection.horizontal) {
            if (cRect.left > bounds.right) break;
          } else {
            if (cRect.top > bounds.bottom) break;
          }
        }
      }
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
                  showDialog(
                    context: context,
                    builder: (context) => BlocProvider.value(
                      value: bloc,
                      child: MergeDialog(
                        cell: toGlobalDefinition(bloc.state),
                        initialStrategy:
                            bloc.state.table.cells[toDefinition()]?.merge,
                        initialSpan: () {
                          final strategy =
                              bloc.state.table.cells[toDefinition()]?.merge;
                          if (strategy is LayoutCellMergeStrategy) {
                            return bloc.state.calculateLocalSpan(
                              toDefinition(),
                              strategy.direction,
                            );
                          }
                          return 1;
                        }(),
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
      size = piece.size.clone();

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

    paint(hints.markerAt(position));
    if (game.preview == null &&
        (game.dragging?.$1 ?? game.bloc.state.selectedCell) == position) {
      paint('selection');
    }
    paint(game.targetMarker(position));
    final pending = game.preview;
    if (foreground && pending != null && pending.to == position) {
      pending.sprite.render(
        canvas,
        position: cell.size / 2,
        size: pending.size,
        anchor: Anchor.center,
      );
    }
  }
}

/// A local preview only. The normal move event commits the drop, if allowed.
class PieceDrag {
  final GameCell _source;
  final SpriteComponent _piece;
  final GlobalVectorDefinition _from;
  final GameObject _object;
  final PointerDownEvent _down;
  GameCell? _target;
  bool _moving = false;
  SpriteComponent? _ghost;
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

  void move(Vector2 point, GameCell? target) {
    if (!_piece.isMounted) return;
    if (!_moving) {
      _moving = true;
      _source.priority = 101; // Above merged cells.
      if (_hints?.moves != null) {
        _source.game.dragging = (_from.position, 0);
        _ghost = SpriteComponent(
          sprite: _piece.sprite,
          size: _piece.size,
          anchor: Anchor.center,
          priority: 4,
        );
        _source.add(_ghost!);
        _piece.opacity = 0.4;
      }
    }
    (_ghost ?? _piece).position =
        _source.game.camera.globalToLocal(point) - _source.position;
    if (_target == target) return;
    _target?.onHoverExit();
    _target = target;
    _target?.onHoverEnter();
  }

  void finish([GameCell? target]) {
    if (!_moving) return;
    _target?.onHoverExit();
    _source.priority = 0;
    if (_ghost != null) {
      _ghost!.removeFromParent();
      _source.game.dragging = null;
      _piece.opacity = 1;
    } else {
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
      target.moveFrom(_from.position, 0);
      return;
    }
    if (cell?.objects.length != 1) return;
    _source.bloc.process(
      ObjectsMoved(_from.table, [0], _from.position, target.toDefinition()),
    );
  }
}

class _GameCellObjectComponent extends SpriteComponent {
  _GameCellObjectComponent({super.paint, super.priority});

  @override
  void render(Canvas canvas) {
    final cell = parent as GameCell;
    final pending = cell.game.preview;
    if (pending != null &&
        (pending.from == cell.toDefinition() ||
            pending.to == cell.toDefinition())) {
      return;
    }
    super.render(canvas);
  }
}

class _GameCellTileComponent extends SpriteComponent {
  _GameCellTileComponent({super.paint, super.priority});
}
