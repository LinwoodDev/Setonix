import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:setonix/board/game.dart';

// Flame's DoubleTapCallbacks holds every single tap, including mouse clicks,
// for 300 ms. Match completed touch taps instead so the first tap acts at once.
class DetailsTapTracker {
  ({Object target, DateTime time, Vector2 position})? _previous;

  bool _isDoubleTap(Object target, TapUpEvent event) {
    final previous = _previous;
    _previous = null;
    if (event.deviceKind != PointerDeviceKind.touch) return false;
    final now = GestureBinding.instance.samplingClock.now();
    final point = event.devicePosition;
    if (previous != null && previous.target == target) {
      final elapsed = now.difference(previous.time);
      if (elapsed >= kDoubleTapMinTime &&
          elapsed <= kDoubleTapTimeout &&
          point.distanceTo(previous.position) <= kDoubleTapSlop) {
        return true;
      }
    }
    _previous = (target: target, time: now, position: point);
    return false;
  }
}

mixin DetailsTapCallbacks
    on HasGameReference<BoardGame>, TapCallbacks, SecondaryTapCallbacks {
  // Avoid retaining a removed hand or cell in the game's tap history.
  late final _tapTarget = Object();

  @override
  @mustCallSuper
  void onSecondaryTapUp(SecondaryTapUpEvent event) {
    game.detailsTaps._previous = null;
    onContextMenu(event.devicePosition);
  }

  @override
  void onTapCancel(TapCancelEvent event) {
    game.detailsTaps._previous = null;
    super.onTapCancel(event);
  }

  @override
  void onTapUp(TapUpEvent event) {
    if (game.isMultiTouchGesture) {
      game.detailsTaps._previous = null;
      return;
    }
    // Scripted boards use a second tap to release a selected card. The
    // sandbox context menu must not consume that tap when it is disabled.
    if (game.detailsTaps._isDoubleTap(_tapTarget, event) &&
        (!game.hasMoveRules || game.bloc.state.world.toolbar.editable)) {
      onContextMenu(event.devicePosition);
    } else {
      onPrimaryTap();
    }
  }

  void onPrimaryTap() {}

  void onContextMenu(Vector2 position);
}
