import 'dart:async';

import 'package:flame/components.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/rendering.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/grid.dart';
import 'package:setonix_api/setonix_api.dart';

class GameBoardBackground extends PositionComponent
    with FlameBlocListenable<WorldBloc, ClientWorldState> {
  static const felt = Color(0xFF103E38);
  Sprite? _sprite;
  bool _isDirty = true;
  late final BoardGrid grid;

  GameBoardBackground({super.size, super.priority});

  @override
  void onLoad() {
    super.onLoad();
    grid = findParent<BoardGrid>()!;
  }

  @override
  void onInitialState(ClientWorldState state) => _isDirty = true;

  @override
  bool listenWhen(ClientWorldState previousState, ClientWorldState newState) =>
      previousState.table.background != newState.table.background ||
      previousState.info.packs != newState.info.packs;

  @override
  void onNewState(ClientWorldState state) => _isDirty = true;

  @override
  void update(double dt) {
    super.update(dt);
    if (_isDirty) {
      _isDirty = false;
      updateBackground(bloc.state);
    }
  }

  @override
  void render(Canvas canvas) {
    final layout = grid.layout;
    if (layout != null && grid.game.usesFelt) {
      // The rectangular grid would suggest drop targets between exposed cards.
      final rect = layout.bounds.shift(-position.toOffset());
      canvas.drawRect(
        grid.game.camera.visibleWorldRect.shift(-position.toOffset()),
        Paint()
          ..shader = const RadialGradient(
            colors: [Color(0xFF19564A), felt],
            radius: 0.5,
          ).createShader(rect),
      );
      final divider = layout.headerDivider;
      if (divider != null) {
        final x = divider - position.x;
        final y = divider - position.y;
        canvas.drawLine(
          layout.horizontal
              ? Offset(x, rect.top + 16)
              : Offset(rect.left + 16, y),
          layout.horizontal
              ? Offset(x, rect.bottom - 16)
              : Offset(rect.right - 16, y),
          Paint()
            ..color = const Color(0x50CAE5CD)
            ..strokeWidth = 1.5,
        );
      }
      return;
    }
    final sprite = _sprite;
    if (sprite == null) {
      final colors = bloc.state.colorScheme;
      canvas.drawRect(size.toRect(), Paint()..color = colors.surfaceContainer);
      final gridPaint = Paint()
        ..color = colors.outlineVariant
        ..strokeWidth = 1;
      for (var x = 0.0; x <= size.x; x += grid.cellSize.x) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.y), gridPaint);
      }
      for (var y = 0.0; y <= size.y; y += grid.cellSize.y) {
        canvas.drawLine(Offset(0, y), Offset(size.x, y), gridPaint);
      }
    } else {
      final scale = sprite.image.width / grid.cellSize.x;
      var rect = size.toRect();
      if (layout != null) {
        // Fill the margins of fitted tables without sliding the pattern on pan.
        final view = grid.game.camera.visibleWorldRect;
        final width = grid.cellSize.x;
        final height = sprite.image.height / scale;
        rect = Rect.fromLTRB(
          (view.left / width).floor() * width,
          (view.top / height).floor() * height,
          (view.right / width).ceil() * width,
          (view.bottom / height).ceil() * height,
        ).shift(-position.toOffset());
      }
      paintImage(
        canvas: canvas,
        rect: rect,
        image: sprite.image,
        repeat: ImageRepeat.repeat,
        scale: scale,
        alignment: Alignment.topLeft,
        filterQuality: FilterQuality.none,
      );
    }
  }

  Future<Sprite?> _loadSprite(
    ClientWorldState state,
    PackItem<BackgroundDefinition>? item,
  ) {
    if (item == null) return Future.value(null);
    return state.assetManager.loadSprite(item.item.texture, item.namespace);
  }

  Future<void> updateBackground(ClientWorldState state) async {
    final backgroundLocation = state.table.background;
    final background =
        await _loadSprite(
          state,
          backgroundLocation == null
              ? null
              : state.assetManager.getBackgroundItem(backgroundLocation),
        ) ??
        await _loadSprite(
          state,
          state.packs
              .map(
                (pack) => pack.value.getBackgroundItems(pack.key).firstOrNull,
              )
              .nonNulls
              .firstOrNull,
        );
    _sprite = background;
  }
}
