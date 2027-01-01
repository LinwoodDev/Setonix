import 'dart:async';
import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/extensions.dart' show OffsetExtension;
import 'package:flame/game.dart';
import 'package:flame_bloc/flame_bloc.dart';
import 'package:flutter/gestures.dart' hide PointerMoveEvent;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide PointerMoveEvent;
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/cell.dart';
import 'package:setonix/board/background.dart';
import 'package:setonix/board/grid.dart';
import 'package:setonix/board/camera_bounds.dart';
import 'package:setonix/board/hand/view.dart';
import 'package:setonix/board/marker.dart';
import 'package:setonix/board/ui_image.dart';
import 'package:setonix/helpers/secondary.dart';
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
  final detailsTaps = DetailsTapTracker();
  final markers = BoardMarkers();
  ItemLocation? _markerMode;
  (VectorDefinition, int)? dragging;
  int? _blockedPointer;
  ({int pointer, Offset start})? _mousePan;
  bool _repositioned = false;
  MovePreview? preview;

  BoardHints? get hints {
    final state = bloc.state;
    final data = state.world.toolbar.boardHints;
    if (data == null || data.table == state.tableName) return data;
    return data.moves == null ? null : const BoardHints(moves: []);
  }

  bool get hasMoveRules => hints?.moves != null;

  bool get usesFelt =>
      hints?.stacks != null && bloc.state.table.background == null;

  @override
  Color backgroundColor() =>
      usesFelt ? GameBoardBackground.felt : super.backgroundColor();

  bool canDrag(VectorDefinition from, int index) =>
      preview?.awaitingUpdate != true && (hints?.canDrag(from, index) ?? true);

  String? moveTarget(VectorDefinition from, int index, VectorDefinition to) =>
      preview?.awaitingUpdate == true ? null : hints?.target(from, index, to);

  String? targetMarker(VectorDefinition cell) {
    final from = dragging?.$1 ?? bloc.state.selectedCell;
    return from == null ? null : moveTarget(from, dragging?.$2 ?? 0, cell);
  }

  VectorDefinition? scriptedSourceFor(VectorDefinition target) {
    final data = hints;
    if (data == null) return null;
    for (final row in data.moves ?? const <List<int>>[]) {
      if (row.length < 6 || row[2] != 0) continue;
      final source = VectorDefinition(row[0], row[1]);
      if (data.markerAt(source) == 'selection' &&
          data.target(source, 0, target) != null) {
        return source;
      }
    }
    return null;
  }

  String? hintMarker(VectorDefinition cell) {
    final data = hints;
    final key = data?.markerAt(cell);
    if (dragging == null || data == null || data.moves == null) return key;
    // The drag supplies its own source and targets. Only suppress markers
    // belonging to a tap-selected move, keeping independent game indicators.
    if (key == 'selection' && data.canDrag(cell, 0)) return null;
    if (key == 'move' && scriptedSourceFor(cell) != null) return null;
    return key;
  }

  void _updateMarkers(double dt) {
    final state = bloc.state;
    final drag = _pieceDrag;
    if (drag != null && !drag.isCurrent) {
      _blockedPointer = drag.pointer;
      drag.finish();
      _pieceDrag = null;
    }
    final mode = state.info.gameMode;
    if (mode != _markerMode) {
      _markerMode = mode;
      final styles = mode == null
          ? null
          : state.assetManager.getModeItem(mode)?.item.markers;
      unawaited(
        markers.configure(state.assetManager, mode, styles ?? const {}),
      );
    }
    if (preview?.finished(dt) == true) preview = null;
  }

  static const _minZoom = 0.4;
  static const _maxZoom = 2.0;
  double? _fitZoom;
  VectorDefinition? _handCell;
  double get minZoom => math.min(_minZoom, _fitZoom ?? _minZoom);
  final _touchPointers = <int, Offset>{};
  PieceDrag? _pieceDrag;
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
      if (event.kind == PointerDeviceKind.mouse &&
          (event.buttons == kSecondaryMouseButton ||
              event.buttons == kMiddleMouseButton) &&
          isLoaded &&
          bloc.state.world.dialogs.isEmpty &&
          !_isOverHand(event.localPosition.toVector2())) {
        _mousePan = (pointer: event.pointer, start: event.localPosition);
        return;
      }
      if (event.kind == PointerDeviceKind.touch) {
        _touchPointers[event.pointer] = event.localPosition;
        if (_touchPointers.length == 2) {
          _multiTouchGesture = true;
          // Flame starts reporting the pan only after crossing its threshold.
          final points = _touchPointers.values;
          _scaleFocalPoint = ((points.first + points.last) / 2).toVector2();
        }
      }
      if (_multiTouchGesture) {
        _pieceDrag?.finish();
        _pieceDrag = null;
      } else if (isLoaded && event.buttons == kPrimaryButton) {
        final cell = _cellAt(event.localPosition);
        _pieceDrag ??= cell?.startPieceDrag(event);
        if (cell != null &&
            _pieceDrag == null &&
            hasMoveRules &&
            bloc.state.table.cells[cell.toDefinition()]?.objects.isNotEmpty ==
                true) {
          _blockedPointer = event.pointer;
        }
      }
    },
    onPointerMove: (event) {
      final pan = _mousePan;
      if (pan != null && pan.pointer == event.pointer) {
        final delta = event.localPosition - pan.start;
        if (delta.distance > computeHitSlop(event.kind, null)) {
          _repositioned = true;
          _moveFocalPoint(
            pan.start.toVector2(),
            event.localPosition.toVector2(),
            camera.viewfinder.zoom,
          );
          _mousePan = (pointer: event.pointer, start: event.localPosition);
        }
        return;
      }
      if (event.kind == PointerDeviceKind.touch) {
        _touchPointers[event.pointer] = event.localPosition;
      }
      final drag = _pieceDrag;
      if (drag == null || !drag.accepts(event.pointer, event.localPosition)) {
        return;
      }
      drag.move(event.localPosition.toVector2(), _cellAt(event.localPosition));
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
    child: MouseRegion(
      onExit: (event) {
        // Flame only dispatches hover stops on moves inside the game widget.
        final stop = PointerMoveEvent.fromPointerHoverEvent(
          this,
          PointerHoverEvent(pointer: event.pointer, position: event.position),
        );
        for (final component in descendants().whereType<HoverCallbacks>()) {
          if (component.isHovered) component.onPointerMoveStop(stop);
        }
      },
      child: child,
    ),
  );

  GameCell? _cellAt(Offset position) {
    final point = position.toVector2();
    if (bloc.state.world.dialogs.isNotEmpty ||
        !size.toRect().contains(position) ||
        _isOverHand(point)) {
      return null;
    }
    return grid
        .componentsAtPoint(camera.globalToLocal(point))
        .whereType<GameCell>()
        .firstOrNull;
  }

  void _endTouch(PointerEvent event) {
    if (_mousePan?.pointer == event.pointer) _mousePan = null;
    if (event.pointer == _blockedPointer) _blockedPointer = null;
    final drag = _pieceDrag;
    if (drag != null && drag.pointer == event.pointer) {
      _pieceDrag = null;
      drag.finish(
        event is PointerUpEvent ? _cellAt(event.localPosition) : null,
      );
    }
    if (_touchPointers.remove(event.pointer) == null) return;
    if (_touchPointers.length < 2) _scaleFocalPoint = null;
    if (_touchPointers.isNotEmpty) return;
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
    camera.viewfinder.zoom = zoom.clamp(minZoom, _maxZoom);
    camera.viewfinder.position += anchor - camera.globalToLocal(to);
  }

  void setZoom(double zoom) {
    camera.viewfinder.zoom = zoom.clamp(minZoom, _maxZoom);
    _persistZoom();
  }

  void _zoomAt(Vector2 point, double factor) {
    _moveFocalPoint(point, point, camera.viewfinder.zoom * factor);
    _persistZoom();
  }

  void _persistZoom() {
    // A fitted table has its own scale, independent of the sandbox preference.
    if (_fitZoom != null) return;
    final zoom = camera.viewfinder.zoom;
    if (zoom != settingsCubit.state.zoom) {
      unawaited(settingsCubit.resetZoom(zoom));
    }
  }

  @override
  void onDragUpdate(DragUpdateEvent event) {
    if (_pieceDrag != null ||
        _mousePan != null ||
        _blockedPointer != null ||
        isMultiTouchGesture ||
        isScaling) {
      return;
    }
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
    _scaleStartZoom = camera.viewfinder.zoom;
    final start = _scaleFocalPoint ?? event.canvasPosition;
    _scaleFocalPoint = _isOverHand(start) ? null : start;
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
    final layout = grid.layout;
    if (layout != null) return layout.bounds;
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
    _updateMarkers(dt);
    if (!_currentCameraVelocity.isZero()) {
      final zoom = camera.viewfinder.zoom;
      camera.stop();
      camera.viewfinder.position += _currentCameraVelocity * dt * 500 / zoom;
    }
    super.update(dt);
    final bounds = boardBounds;
    final view = camera.viewfinder;
    // Fit once with space for the hand and its label, even while hidden.
    // Selecting a cell must not change the scale or move the fitted board.
    final bottomInset = grid.layout == null || bloc.state.showHand
        ? _hand.height + 8.0
        : 12.0;
    final selected = bloc.state.showHand ? bloc.state.selectedCell : null;
    // At manual zoom or on an unbounded table, reveal the selected cell once
    // so the player can still pan freely while the hand is open.
    if (selected != null && selected != _handCell) {
      final cellBottom =
          grid.layout?.strips[selected]?.bottom ??
          (selected.y + 1) * grid.cellSize.y;
      final visibleBottom =
          camera.visibleWorldRect.bottom - bottomInset / view.zoom;
      if (cellBottom > visibleBottom) {
        view.position += Vector2(0, cellBottom - visibleBottom);
      }
    }
    _handCell = selected;
    if (bounds == null) {
      if (_fitZoom != null) {
        _fitZoom = null;
        view.zoom = settingsCubit.state.zoom.clamp(_minZoom, _maxZoom);
      }
      return;
    }

    // Scripts can supply the bounds and the floating toolbar in separate frames.
    final viewport = camera.viewport.virtualSize;
    final hasToolbar =
        hasMoveRules ||
        bloc.state.world.toolbar.actions.any((action) => action.showInToolbar);
    final topInset = hasToolbar ? 80.0 : 0.0;
    final availableHeight = viewport.y - topInset - bottomInset;
    // Keep cells at least 16 pixels wide to bound work on very large tables.
    final fit = math
        .min(viewport.x / bounds.width, availableHeight / bounds.height)
        .clamp(16 / grid.cellSize.x, _maxZoom);
    if (fit != _fitZoom) {
      _repositioned = false;
      // Flame stores the zoom in a float32 vector.
      final followFit =
          _fitZoom == null || (view.zoom - _fitZoom!).abs() < 1e-6;
      _fitZoom = fit;
      if (followFit) view.zoom = fit;
    }
    final position = view.position;
    final constrained = constrainBoardCamera(
      bounds,
      Size(viewport.x / view.zoom, viewport.y / view.zoom),
      Offset(position.x, position.y),
      topInset: topInset / view.zoom,
      bottomInset: bottomInset / view.zoom,
      allowReposition: _repositioned,
    ).toVector2();
    // Flame's position getter returns a copy. Use the setter after move effects.
    if (position != constrained) view.position = constrained;
  }

  bool dismissDialog() {
    final dialog = bloc.state.world.dialogs.firstOrNull;
    if (dialog == null) return false;
    bloc.process(DialogCloseRequest(dialog.id, GameDialogValue()));
    return true;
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
          if (dismissDialog()) return KeyEventResult.handled;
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
