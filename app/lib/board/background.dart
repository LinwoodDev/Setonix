import 'dart:async';

import 'package:flame/components.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/rendering.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/grid.dart';
import 'package:setonix/helpers/pack_color.dart';

class GameBoardBackground extends PositionComponent
    with FlameBlocListenable<WorldBloc, ClientWorldState> {
  Color? _fill, _dividerColor;
  RadialGradient? _gradient;
  int _revision = 0;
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
    final view = grid.game.camera.visibleWorldRect;
    final rect = (grid.game.boardBounds ?? view).shift(-position.toOffset());
    final fill = _fill;
    if (fill != null) {
      canvas.drawRect(
        view.shift(-position.toOffset()),
        Paint()
          ..color = fill
          ..shader = _gradient?.createShader(rect),
      );
    }
    final sprite = _sprite;
    if (sprite == null && fill == null) {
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
    } else if (sprite != null) {
      final scale = sprite.image.width / grid.cellSize.x;
      var textureRect = size.toRect();
      if (layout != null) {
        // Fill the margins of fitted tables without sliding the pattern on pan.
        final width = grid.cellSize.x;
        final height = sprite.image.height / scale;
        textureRect = Rect.fromLTRB(
          (view.left / width).floor() * width,
          (view.top / height).floor() * height,
          (view.right / width).ceil() * width,
          (view.bottom / height).ceil() * height,
        ).shift(-position.toOffset());
      }
      paintImage(
        canvas: canvas,
        rect: textureRect,
        image: sprite.image,
        repeat: ImageRepeat.repeat,
        scale: scale,
        alignment: Alignment.topLeft,
        filterQuality: FilterQuality.none,
      );
    }

    final divider = layout?.headerDivider;
    final color = _dividerColor;
    if (divider != null && color != null) {
      final x = divider - position.x;
      final y = divider - position.y;
      canvas.drawLine(
        layout!.horizontal
            ? Offset(x, rect.top + 16)
            : Offset(rect.left + 16, y),
        layout.horizontal
            ? Offset(x, rect.bottom - 16)
            : Offset(rect.right - 16, y),
        Paint()
          ..color = color
          ..strokeWidth = 1.5,
      );
    }
  }

  Future<void> updateBackground(ClientWorldState state) async {
    final revision = ++_revision;
    final location = state.table.background;
    final selected = location == null
        ? null
        : state.assetManager.getBackgroundItem(location);
    final candidates = [
      ?selected,
      ...state.packs
          .map((pack) => pack.value.getBackgroundItems(pack.key).firstOrNull)
          .nonNulls,
    ];
    for (final item in candidates) {
      final definition = item.item;
      final colors = definition.colors.map(parsePackColor).nonNulls.toList();
      final sprite = definition.texture.isEmpty
          ? null
          : await state.assetManager.loadSprite(
              definition.texture,
              item.namespace,
            );
      if (revision != _revision) return;
      if (sprite == null && colors.isEmpty) continue;
      _sprite = sprite;
      _fill = colors.firstOrNull;
      _gradient = colors.length > 1 ? RadialGradient(colors: colors) : null;
      _dividerColor = parsePackColor(definition.dividerColor);
      return;
    }
    _sprite = null;
    _fill = _dividerColor = null;
    _gradient = null;
  }
}
