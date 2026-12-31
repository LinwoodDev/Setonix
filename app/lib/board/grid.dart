import 'package:flame/components.dart';
import 'package:flame/extensions.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/cell.dart';
import 'package:setonix/board/background.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/helpers/vector.dart';

class BoardGrid extends PositionComponent
    with
        HasGameReference<BoardGame>,
        FlameBlocListenable<WorldBloc, ClientWorldState> {
  final Vector2 cellSize;
  static const _padding = 3.0;
  Rect? _lastViewport;
  late final GameBoardBackground _background;

  BoardGrid({required this.cellSize});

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

  void _updateGrid() {
    final viewport = this.viewport;
    if (viewport == _lastViewport) return;
    final currentSize = cellSize;
    _background.position.setValues(viewport.left, viewport.top);
    _background.size.setValues(viewport.width, viewport.height);
    // Remove components that are out of the viewport
    removeAll(
      children.where((element) {
        if (element is! GameCell) return false;
        final Rect bounds = element.toRect();
        return !bounds.overlaps(viewport);
      }),
    );
    final existingPositions = children
        .whereType<GameCell>()
        .map((e) => e.position)
        .fold<Set<Vector2>>({}, (set, pos) {
          set.add(pos);
          return set;
        });

    void tryAddCell(Vector2 position) {
      final definition = (position.clone()..divide(cellSize)).toDefinition();
      if (!bloc.state.table.containsCell(definition)) return;
      final parentDefinition = bloc.state.getLocalParentCell(definition);
      if (!bloc.state.table.containsCell(parentDefinition)) return;
      final parentPosition = parentDefinition.toVector()..multiply(cellSize);

      if (!existingPositions.contains(parentPosition)) {
        add(_createCell(position: parentPosition, size: currentSize));
        existingPositions.add(parentPosition);
      }
    }

    // Stay within the new viewport even when jumping to a distant waypoint
    // or invalidating the grid while far from the origin.
    for (var x = viewport.left; x < viewport.right; x += currentSize.x) {
      for (var y = viewport.top; y < viewport.bottom; y += currentSize.y) {
        final position = Vector2(x, y);
        if (!existingPositions.contains(position)) tryAddCell(position);
      }
    }

    _lastViewport = viewport;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _updateGrid();
  }

  @override
  void onParentResize(Vector2 maxSize) {
    super.onParentResize(maxSize);
    _lastViewport = null;
  }

  Component _createCell({required Vector2 position, required Vector2 size}) =>
      GameCell(position: position, size: size);
}
