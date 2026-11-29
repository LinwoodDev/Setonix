import 'package:flame/game.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _boardOrigin = Offset(100, 80);

Future<BoardGame> _openBoard(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final settings = SettingsCubit(await SharedPreferences.getInstance());
  final network = NetworkService(settings);
  final multiplayer = MultiplayerCubit(network);
  final bloc = WorldBloc(
    multiplayer: multiplayer,
    fileSystem: SetonixFileSystem(),
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
  );
  final board = BoardGame(
    bloc: bloc,
    settingsCubit: settings,
    contextMenuController: ContextMenuController(),
    onEscape: () {},
    onChat: () {},
  );
  addTearDown(() async {
    await bloc.close();
    await multiplayer.close();
    network.dispose();
    await settings.close();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Stack(
        children: [
          Positioned(
            left: _boardOrigin.dx,
            top: _boardOrigin.dy,
            width: 600,
            height: 450,
            child: board.listenForPointerInput(GameWidget(game: board)),
          ),
        ],
      ),
    ),
  );
  for (var i = 0; i < 100 && !board.isLoaded; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(board.isLoaded, isTrue);
  await tester.pump(const Duration(milliseconds: 16));
  return board;
}

void main() {
  test(
    'zoom and sensitivity load integer values from browser preferences',
    () async {
      SharedPreferences.setMockInitialValues({
        'zoom': 1,
        'scrollSensitivity': 2,
      });
      final settings = SetonixSettings.fromPrefs(
        await SharedPreferences.getInstance(),
      );
      expect(settings.zoom, 1.0);
      expect(settings.scrollSensitivity, 2.0);
    },
  );

  testWidgets('wheel pans, Shift swaps axes, and Ctrl zooms at the cursor', (
    tester,
  ) async {
    final board = await _openBoard(tester);
    const point = Offset(280, 220);
    final viewfinder = board.camera.viewfinder;
    final before = viewfinder.position.clone();

    Future<void> scroll() async {
      await tester.sendEventToBinding(
        const PointerScrollEvent(position: point, scrollDelta: Offset(0, -100)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }

    await scroll();
    expect(viewfinder.zoom, 1);
    expect(viewfinder.position.x, closeTo(before.x, 0.001));
    expect(viewfinder.position.y, closeTo(before.y - 25, 0.001));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftRight);
    await scroll();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftRight);
    expect(viewfinder.position.x, closeTo(before.x - 25, 0.001));
    expect(viewfinder.position.y, closeTo(before.y - 25, 0.001));

    final localPoint = point - _boardOrigin;
    final cursor = Vector2(localPoint.dx, localPoint.dy);
    final anchored = board.camera.globalToLocal(cursor);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlRight);
    await scroll();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlRight);
    expect(viewfinder.zoom, greaterThan(1));
    expect(
      board.camera.globalToLocal(cursor).distanceTo(anchored),
      lessThan(0.001),
    );

    final previousZoom = viewfinder.zoom;
    await tester.sendEventToBinding(
      const PointerScaleEvent(position: point, scale: 1.5),
    );
    expect(viewfinder.zoom, greaterThan(previousZoom));
    expect(
      board.camera.globalToLocal(cursor).distanceTo(anchored),
      lessThan(0.001),
    );
    expect(board.settingsCubit.state.zoom, viewfinder.zoom);
  });

  testWidgets('touch drags pan and vertical pinches zoom', (tester) async {
    final board = await _openBoard(tester);
    final viewfinder = board.camera.viewfinder;
    final before = viewfinder.position.clone();
    final finger = await tester.startGesture(const Offset(240, 180));
    for (var step = 0; step < 8; step++) {
      await finger.moveBy(const Offset(12, 6));
    }
    await finger.up();
    await tester.pump(const Duration(milliseconds: 16));
    expect(viewfinder.position.x, lessThan(before.x - 45));
    expect(viewfinder.position.y, lessThan(before.y));
    expect(viewfinder.zoom, 1);

    final top = await tester.startGesture(const Offset(350, 240));
    final bottom = await tester.startGesture(const Offset(350, 340));
    await top.moveBy(const Offset(0, -30));
    await bottom.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 16));
    expect(viewfinder.zoom, closeTo(1.6, 0.02));

    await top.moveBy(const Offset(0, -45));
    await bottom.moveBy(const Offset(0, 45));
    expect(viewfinder.zoom, 2);
    final atLimit = viewfinder.position.clone();
    await top.moveBy(const Offset(32, 0));
    await bottom.moveBy(const Offset(32, 0));
    expect(viewfinder.zoom, 2);
    expect(viewfinder.position.x, closeTo(atLimit.x - 16, 0.01));
    await top.up();
    await bottom.up();
    expect(board.settingsCubit.state.zoom, 2);
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets(
    'trackpad pan and zoom preserve the focal point on an offset board',
    (tester) async {
      final board = await _openBoard(tester);
      final trackpad = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      const start = Offset(350, 250);
      const movement = Offset(40, 25);
      final from = start - _boardOrigin;
      final anchor = board.camera.globalToLocal(Vector2(from.dx, from.dy));
      await trackpad.panZoomStart(start);
      await trackpad.panZoomUpdate(start, pan: movement, scale: 1.5);
      await trackpad.panZoomEnd();
      expect(board.camera.viewfinder.zoom, closeTo(1.5, 0.001));
      final to = from + movement;
      final worldPoint = board.camera.globalToLocal(Vector2(to.dx, to.dy));
      expect(worldPoint.distanceTo(anchor), lessThan(0.001));
    },
  );
}
