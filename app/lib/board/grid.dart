import 'package:flame/components.dart';
import 'package:flame/extensions.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/widgets.dart' show Curves, WidgetsBinding, MediaQuery;
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/cell.dart';
import 'package:setonix/board/background.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/board/stack_layout.dart';
import 'package:setonix/helpers/vector.dart';
import 'package:setonix_api/setonix_api.dart';

class BoardGrid extends PositionComponent
    with
        HasGameReference<BoardGame>,
        FlameBlocListenable<WorldBloc, ClientWorldState> {
  final Vector2 cellSize;
  static const _padding = 3.0;
  Rect? _lastViewport;
  Rect? _startBounds;
  double _progress = 1;
  static const _transitionSeconds = 0.22;

  Rect? get stackBounds => _interpolateBounds(layout?.bounds);

  Rect? _interpolateBounds(Rect? target) {
    if (_progress == 1 || target == null) return target;
    return Rect.lerp(
      _startBounds,
      target,
      Curves.easeOutCubic.transform(_progress),
    );
  }

  Size? _stackViewport;
  GameTable? _layoutTable;
  StackedCellMergeStrategy? _stacks;
  StackLayout? _layout, _renderedLayout;
  late final GameBoardBackground _background;

  BoardGrid({required this.cellSize});

  bool get animateCards => layout != null && !_disableAnimations;

  bool get _disableAnimations =>
      game.buildContext
          ?.getInheritedWidgetOfExactType<MediaQuery>()
          ?.data
          .disableAnimations ??
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;

  final _origins = <VectorDefinition, ({GameObject card, Vector2 point})>{};
  double _remaining = 0;

  // Only an accepted move produces the expected cards at these destinations.
  // Never guess a card's identity from an anonymous back or a duplicate rank.
  void rememberMove(VectorDefinition from, VectorDefinition to, Vector2? drop) {
    _origins.clear();
    if (!animateCards) return;
    final board = layout!;
    if (board.strategy.spacing != null) return;
    final table = game.bloc.state.table;
    bool inColumn(int row) => row >= board.firstRow && row <= board.lastRow;
    final first = board.strips[from];
    if (first == null) return;
    final start = board.cardOrigin(first).toVector2();
    final append = inColumn(to.y) && table.getCell(to).objects.isNotEmpty;
    final offset = drop == null ? Vector2.zero() : drop - start;
    var row = from.y;
    var target = to.y + (append ? 1 : 0);
    do {
      final source = VectorDefinition(from.x, row);
      final card = table.cells[source]?.objects.firstOrNull;
      final strip = board.strips[source];
      if (card == null || card.hidden || strip == null) break;
      _origins[VectorDefinition(to.x, target)] = (
        card: card,
        point: board.cardOrigin(strip).toVector2() + offset,
      );
      row++;
      target++;
    } while (inColumn(from.y) && inColumn(row));
    _remaining = 1;
  }

  Vector2? takeOrigin(VectorDefinition to, GameObject card) {
    final origin = _origins[to];
    if (origin?.card != card) return null;
    return _origins.remove(to)?.point;
  }

  StackLayout? get layout {
    final stacks = game.hints?.stacks;
    final table = game.bloc.state.table;
    final viewport = stacks == null ? null : game.stackViewport;
    if (_stacks != stacks ||
        !identical(table, _layoutTable) ||
        viewport != _stackViewport) {
      _stackViewport = viewport;
      if (_stacks != stacks) _origins.clear();
      _layoutTable = table;
      _stacks = stacks;
      final previous = _interpolateBounds(_layout?.bounds);
      final sameStrategy = _layout?.strategy == stacks;
      _layout = StackLayout.build(
        table,
        stacks,
        cellSize.toSize(),
        viewport: viewport,
      );
      if (previous != null && previous != _layout?.bounds) {
        _startBounds = previous;
        _progress = sameStrategy && !_disableAnimations ? 0 : 1;
      }
    }
    return _layout;
  }

  @override
  void onLoad() {
    super.onLoad();
    _background = GameBoardBackground(priority: -1);
    add(_background);
  }

  @override
  bool listenWhen(ClientWorldState previousState, ClientWorldState newState) {
    return previousState.table != newState.table;
  }

  @override
  void onNewState(ClientWorldState state) {
    _lastViewport = null;
  }

  Rect get viewport {
    final Rect viewport = game.camera.visibleWorldRect;
    final currentSize = cellSize;
    final padded = Rect.fromLTRB(
      (viewport.left / currentSize.x - _padding).floor() * currentSize.x,
      (viewport.top / currentSize.y - _padding).floor() * currentSize.y,
      (viewport.right / currentSize.x + _padding).ceil() * currentSize.x,
      (viewport.bottom / currentSize.y + _padding).ceil() * currentSize.y,
    );
    final bounds = game.boardBounds;
    return bounds == null ? padded : padded.intersect(bounds);
  }

  void _updateStacks(StackLayout layout) {
    final existing = {
      for (final cell in children.whereType<GameCell>())
        if (!cell.isRemoving) cell.toDefinition(): cell,
    };
    for (final entry in layout.strips.entries) {
      final definition = entry.key;
      final strip = entry.value;
      final cell =
          existing.remove(definition) ??
          GameCell(definition: definition, size: cellSize);
      final origin = layout.cardOrigin(strip);
      cell.position.setValues(origin.dx, origin.dy);
      cell.exposedStrip = strip.shift(-origin);
      cell.priority = definition.y - layout.firstRow + 1;
      if (cell.parent == null) add(cell);
    }
    removeAll(existing.values);
  }

  void _updateGrid() {
    final stacks = layout;
    final viewport = this.viewport;
    if (viewport == _lastViewport && identical(_renderedLayout, stacks)) return;
    final currentSize = cellSize;
    _background.position.setValues(viewport.left, viewport.top);
    _background.size.setValues(viewport.width, viewport.height);
    if (_renderedLayout?.strategy.startEdge != stacks?.strategy.startEdge) {
      removeAll(children.whereType<GameCell>());
    }
    final changed = !identical(_renderedLayout, stacks);
    _renderedLayout = stacks;
    if (stacks != null) {
      if (changed) _updateStacks(stacks);
      _lastViewport = viewport;
      return;
    }
    // Remove components that are out of the viewport
    removeAll(
      children.where((element) {
        if (element is! GameCell) return false;
        final Rect bounds = element.toRect();
        return !bounds.overlaps(viewport);
      }),
    );
    // A stack can extend to the left or above its logical parent cell.
    // Deduplicate by that parent, even when the visible origin has moved.
    final existing = {
      for (final cell in children.whereType<GameCell>())
        if (!cell.isRemoving) cell.definition,
    };

    void tryAddCell(Vector2 position) {
      final definition = (position.clone()..divide(cellSize)).toDefinition();
      if (!bloc.state.table.containsCell(definition)) return;
      final parentDefinition = bloc.state.getLocalParentCell(definition);
      if (!bloc.state.table.containsCell(parentDefinition)) return;
      if (existing.add(parentDefinition)) {
        add(
          GameCell(
            definition: parentDefinition,
            position: parentDefinition.toVector()..multiply(cellSize),
            size: currentSize,
          ),
        );
      }
    }

    // Stay within the new viewport even when jumping to a distant waypoint
    // or invalidating the grid while far from the origin.
    for (var x = viewport.left; x < viewport.right; x += currentSize.x) {
      for (var y = viewport.top; y < viewport.bottom; y += currentSize.y) {
        final position = Vector2(x, y);
        tryAddCell(position);
      }
    }

    _lastViewport = viewport;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_progress < 1) {
      _progress = animateCards
          ? (_progress + dt / _transitionSeconds).clamp(0.0, 1.0)
          : 1;
    }
    if (_origins.isNotEmpty && ((_remaining -= dt) <= 0 || !animateCards)) {
      _origins.clear();
    }
    _updateGrid();
  }

  @override
  void onParentResize(Vector2 maxSize) {
    super.onParentResize(maxSize);
    _lastViewport = null;
  }
}
