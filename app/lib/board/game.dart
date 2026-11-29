import 'dart:async';
import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/extensions.dart' show OffsetExtension;
import 'package:flame/game.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/grid.dart';
import 'package:setonix/board/camera_bounds.dart';
import 'package:setonix/board/hand/view.dart';
import 'package:setonix/board/ui_image.dart';
import 'package:setonix/helpers/vector.dart';
import 'package:setonix_api/setonix_api.dart';

class BoardGame extends FlameGame
    with
        ScrollCallbacks,
        KeyboardEvents,
        HasCollisionDetection,
        DragCallbacks,
        ScaleCallbacks {
  final VoidCallback onEscape;
  final VoidCallback onChat;
  final ContextMenuController contextMenuController;
  late final Sprite selectionSprite, blankSprite;
  late final GameHand _hand;
  late final BoardGrid grid;
  final WorldBloc bloc;
  final SettingsCubit settingsCubit;

  static const _minZoom = 0.4;
  static const _maxZoom = 2.0;
  final _touchPointers = <int>{};
  bool _multiTouchGesture = false;
  bool get isMultiTouchGesture => _multiTouchGesture;
  bool get isZoomModifierPressed => HardwareKeyboard.instance.isControlPressed;

  BoardGame({
    required this.bloc,
    required this.contextMenuController,
    required this.onEscape,
    required this.onChat,
    required this.settingsCubit,
  });

  @override
  FutureOr<void> onLoad() async {
    add(ScreenHitbox());
    FlameBlocProvider provider =
        FlameBlocProvider<WorldBloc, ClientWorldState>.value(value: bloc);
    provider = provider;
    await add(
      FlameBlocProvider<SettingsCubit, SetonixSettings>.value(
        value: settingsCubit,
        children: [
          provider,
          FlameBlocListener<SettingsCubit, SetonixSettings>(
            listenWhen: (previousState, newState) =>
                previousState.zoom != newState.zoom,
            onNewState: (state) {
              camera.viewfinder.zoom = state.zoom.clamp(_minZoom, _maxZoom);
            },
          ),
        ],
      ),
    );
    provider.addAll([camera, world]);
    camera.viewfinder.zoom = settingsCubit.state.zoom.clamp(_minZoom, _maxZoom);
    // These UI sprites are drawn locally so board loading does not depend on
    // image files that are absent from the application bundle.
    selectionSprite = await _createUiSprite(selection: true);
    blankSprite = await _createUiSprite(selection: false);
    _hand = GameHand();
    camera.viewport.add(_hand);
    camera.moveTo(camera.viewport.virtualSize * 0.5);
    grid = BoardGrid(cellSize: Vector2.all(128));
    world.add(grid);
    _updateLocale();
  }

  Future<Sprite> _createUiSprite({required bool selection}) async =>
      Sprite(await createBoardUiImage(selection: selection));

  @override
  void onAttach() {
    _updateLocale();
  }

  void _updateLocale() {
    final context = buildContext;
    if (context == null) return;
    bloc.state.assetManager.currentLocale = Localizations.localeOf(context)
        .languageCode;
  }

  Widget listenForPointerInput(Widget child) => Listener(
    onPointerDown: (event) {
      if (event.kind != PointerDeviceKind.touch) return;
      _touchPointers.add(event.pointer);
      if (_touchPointers.length > 1) _multiTouchGesture = true;
    },
    onPointerUp: _endTouch,
    onPointerCancel: _endTouch,
    onPointerPanZoomStart: _startTrackpadGesture,
    onPointerPanZoomUpdate: _updateTrackpadGesture,
    onPointerPanZoomEnd: _endTrackpadGesture,
    // Flutter web emits scale signals for Ctrl-wheel and trackpad pinches.
    onPointerSignal: (event) {
      if (!isLoaded || event is! PointerScaleEvent) return;
      final point = event.localPosition.toVector2();
      _zoomAt(point, math.pow(event.scale, 0.4).toDouble());
    },
    child: child,
  );

  void _endTouch(PointerEvent event) {
    if (!_touchPointers.remove(event.pointer) || _touchPointers.isNotEmpty) {
      return;
    }
    // The drag dispatcher sees the final pointer-up after this listener.
    scheduleMicrotask(() {
      if (_touchPointers.isEmpty) _multiTouchGesture = false;
    });
  }

  bool _isOverHand(Vector2 point) =>
      _hand.isMounted &&
      _hand.isShowing &&
      _hand.containsPoint(camera.viewport.globalToLocal(point));

  void _moveFocalPoint(Vector2 from, Vector2 to, double zoom) {
    camera.stop();
    final anchor = camera.globalToLocal(from);
    camera.viewfinder.zoom = zoom.clamp(_minZoom, _maxZoom);
    camera.viewfinder.position += anchor - camera.globalToLocal(to);
  }

  void _zoomAt(Vector2 point, double factor) {
    _moveFocalPoint(point, point, camera.viewfinder.zoom * factor);
    _persistZoom();
  }

  void _persistZoom() {
    final zoom = camera.viewfinder.zoom;
    if (zoom != settingsCubit.state.zoom) {
      unawaited(settingsCubit.resetZoom(zoom));
    }
  }

  @override
  void onDragUpdate(DragUpdateEvent event) {
    if (_touchPointers.length > 1 || isScaling) return;
    _moveFocalPoint(
      event.canvasStartPosition,
      event.canvasEndPosition,
      camera.viewfinder.zoom,
    );
  }

  double _scaleStartZoom = 1;
  Vector2? _scaleFocalPoint;
  int? _scalePointerCount;

  @override
  void onScaleStart(ScaleStartEvent event) {
    super.onScaleStart(event);
    _scalePointerCount = null;
    if (!_isOverHand(event.canvasPosition)) {
      _scaleStartZoom = camera.viewfinder.zoom;
      _scaleFocalPoint = event.canvasPosition;
    }
  }

  @override
  void onScaleUpdate(ScaleUpdateEvent event) {
    final previous = _scaleFocalPoint;
    if (previous == null || event.scale <= 0) return;
    final focalPoint = event.canvasStartPosition;
    final previousCount = _scalePointerCount;
    _scaleFocalPoint = focalPoint;
    _scalePointerCount = event.pointerCount;
    if (previousCount != null && previousCount != event.pointerCount) {
      _scaleStartZoom = camera.viewfinder.zoom / event.scale;
      return;
    }
    _moveFocalPoint(previous, focalPoint, _scaleStartZoom * event.scale);
  }

  @override
  void onScaleEnd(ScaleEndEvent event) {
    super.onScaleEnd(event);
    _scaleFocalPoint = null;
    _persistZoom();
  }

  (double, bool)? _trackpadGesture;

  void _startTrackpadGesture(PointerPanZoomStartEvent event) {
    if (!isLoaded) return;
    _trackpadGesture = (
      camera.viewfinder.zoom,
      _isOverHand(event.localPosition.toVector2()),
    );
  }

  void _updateTrackpadGesture(PointerPanZoomUpdateEvent event) {
    final gesture = _trackpadGesture;
    if (gesture == null) return;
    final (zoom, overHand) = gesture;
    if (overHand) {
      _hand.dragScroll(event.localPanDelta.dx);
      return;
    }
    final focalPoint = event.position + event.pan;
    _moveFocalPoint(
      convertGlobalToLocalCoordinate((focalPoint - event.panDelta).toVector2()),
      convertGlobalToLocalCoordinate(focalPoint.toVector2()),
      zoom * event.scale,
    );
  }

  void _endTrackpadGesture(PointerPanZoomEndEvent event) {
    if (_trackpadGesture == null) return;
    _trackpadGesture = null;
    _persistZoom();
  }

  @override
  void onScroll(ScrollEvent event) {
    if (isZoomModifierPressed) {
      _zoomAt(event.canvasPosition, math.exp(-event.scrollDelta.y / 500));
      return;
    }
    final delta = event.scrollDelta;
    final pan = HardwareKeyboard.instance.isShiftPressed
        ? Vector2(delta.y, delta.x)
        : delta;
    final sensitivity = settingsCubit.state.scrollSensitivity.clamp(0.1, 10);
    _moveFocalPoint(
      pan * (sensitivity / 4),
      Vector2.zero(),
      camera.viewfinder.zoom,
    );
  }

  Vector2 _currentCameraVelocity = Vector2.zero();

  Rect? get boardBounds {
    final table = bloc.state.table;
    if (!table.isRestricted) return null;
    final minimum = table.minCell!;
    final maximum = table.maxCell!;
    return Rect.fromLTRB(
      math.min(minimum.x, maximum.x) * grid.cellSize.x,
      math.min(minimum.y, maximum.y) * grid.cellSize.y,
      (math.max(minimum.x, maximum.x) + 1) * grid.cellSize.x,
      (math.max(minimum.y, maximum.y) + 1) * grid.cellSize.y,
    );
  }

  @override
  void update(double dt) {
    if (!_currentCameraVelocity.isZero()) {
      final zoom = camera.viewfinder.zoom;
      camera.stop();
      camera.viewfinder.position += _currentCameraVelocity * dt * 500 / zoom;
    }
    super.update(dt);
    final bounds = boardBounds;
    if (bounds != null) {
      final visible = camera.visibleWorldRect;
      final position = camera.viewfinder.position;
      final constrained = constrainBoardCamera(
        bounds,
        visible.size,
        Offset(position.x, position.y),
      );
      // moveTo() installs an effect and cancels pending pan/zoom movement.
      // Clamp the position after those effects have been applied instead.
      position.setValues(constrained.dx, constrained.dy);
    }
  }

  @override
  KeyEventResult onKeyEvent(
    KeyEvent event,
    Set<LogicalKeyboardKey> keysPressed,
  ) {
    var handled = false;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        if (event is KeyDownEvent) {
          if (bloc.state.showHand) {
            bloc.add(HandChanged(show: false));
          } else {
            onEscape();
          }
        }
        handled = true;
      case LogicalKeyboardKey.tab:
        if (event is KeyDownEvent) bloc.add(HandChanged.toggle());
        handled = true;
      case LogicalKeyboardKey.keyT:
        if (event is KeyDownEvent) onChat();
        handled = true;
      case LogicalKeyboardKey.keyW:
      case LogicalKeyboardKey.keyS:
      case LogicalKeyboardKey.keyA:
      case LogicalKeyboardKey.keyD:
        handled = true;
      case LogicalKeyboardKey.arrowLeft:
        if (bloc.state.showHand) {
          if (event is KeyDownEvent) _hand.moveLeft();
          handled = true;
        }
      case LogicalKeyboardKey.arrowRight:
        if (bloc.state.showHand) {
          if (event is KeyDownEvent) _hand.moveRight();
          handled = true;
        }
    }
    Vector2 nextCameraVelocity = Vector2.zero();
    if (keysPressed.contains(LogicalKeyboardKey.keyW)) {
      nextCameraVelocity += Vector2(0, -1);
    }
    if (keysPressed.contains(LogicalKeyboardKey.keyS)) {
      nextCameraVelocity += Vector2(0, 1);
    }
    if (keysPressed.contains(LogicalKeyboardKey.keyA)) {
      nextCameraVelocity += Vector2(-1, 0);
    }
    if (keysPressed.contains(LogicalKeyboardKey.keyD)) {
      nextCameraVelocity += Vector2(1, 0);
    }
    if (nextCameraVelocity != _currentCameraVelocity) {
      _currentCameraVelocity = nextCameraVelocity;
    }
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void showContextMenu({
    required Widget Function(BuildContext, VoidCallback onClose)
    contextMenuBuilder,
  }) {
    final context = buildContext;
    if (context == null) return;
    contextMenuController.show(
      context: context,
      contextMenuBuilder: (context) =>
          contextMenuBuilder(context, contextMenuController.remove),
    );
  }

  void teleport(GlobalVectorDefinition position) {
    final table = position.table;
    if (table != bloc.state.world.tableName) {
      bloc.add(TableSwitched(table));
    }
    final cellSize = grid.cellSize;
    camera.moveTo(
      (position.position.toVector()..multiply(cellSize)) + cellSize / 2,
    );
  }
}
