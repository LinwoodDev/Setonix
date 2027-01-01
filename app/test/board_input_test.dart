import 'package:flame/components.dart'
    show CameraComponent, NineTileBoxComponent;
import 'package:flame/game.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide TableCell;
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/board/cell.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/board/hand/item.dart';
import 'package:setonix/board/hand/view.dart';
import 'package:setonix/pages/game/dialog.dart';
import 'package:setonix/pages/game/filter.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _boardOrigin = Offset(100, 80);

Future<BoardGame> _openBoard(
  WidgetTester tester, {
  GameTable? table,
  bool controls = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = SettingsCubit(await SharedPreferences.getInstance());
  final network = NetworkService(settings);
  final multiplayer = MultiplayerCubit(network);
  final bloc = WorldBloc(
    multiplayer: multiplayer,
    table: table,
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
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Stack(
        children: [
          Positioned(
            left: _boardOrigin.dx,
            top: _boardOrigin.dy,
            width: 600,
            height: 450,
            child: BlocProvider.value(
              value: bloc,
              child: board.listenForPointerInput(
                GameWidget(
                  game: board,
                  initialActiveOverlays: controls ? const ['filter'] : const [],
                  overlayBuilderMap: {
                    'filter': (_, _) => const GameFilterView(),
                  },
                ),
              ),
            ),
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

  testWidgets(
    'scripted dialogs present custom metrics and dismiss on a phone',
    (tester) async {
      final board = await _openBoard(tester);
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      board.bloc.add(
        DialogOpened(
          GameDialog(
            id: 'stats',
            title: 'Expedition',
            metrics: const {'Distance': '12 km', 'Travel time': '01:05'},
            actions: [GameDialogButton('Back to map', id: 'back')],
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: BlocProvider.value(
            value: board.bloc,
            child: const GameDialogOverlay(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Distance'), findsOneWidget);
      expect(find.text('01:05'), findsOneWidget);
      await tester.tap(find.text('Back to map'));
      await tester.pumpAndSettle();
      expect(find.text('Expedition'), findsNothing);
    },
  );

  testWidgets('Klondike animates the camera only when piles need more space', (
    tester,
  ) async {
    final board = await _openBoard(tester);
    final camera = board.camera.viewfinder;
    Future<void> showPile(int count) async {
      final table =
          const GameTable(
            minCell: VectorDefinition.zero,
            maxCell: VectorDefinition(6, 19),
          ).copyWith.cellsBox(
            content: {
              for (var y = 1; y <= count; y++)
                VectorDefinition(0, y): TableCell(
                  objects: [GameObject(ItemLocation('core', 'cards'))],
                ),
            },
          );
      board.bloc.add(
        ToolbarUpdated(
          GameToolbar(
            boardHints: BoardHints(
              moves: const [],
              view: table,
              stacks: const StackedCellMergeStrategy(
                firstRow: 1,
                lastRow: 19,
                visiblePercentage: 46,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      final layout = board.grid.layout!;
      final last = layout.strips[VectorDefinition(0, count)]!;
      expect(last.height, closeTo(128, 0.001));
      expect(last.bottom, lessThanOrEqualTo(layout.bounds.bottom + 0.001));
    }

    await showPile(3);
    final zoom = camera.zoom;
    final position = camera.position.clone();
    await tester.pump(const Duration(milliseconds: 200));
    await showPile(7);
    await tester.pump(const Duration(milliseconds: 250));
    expect(camera.zoom, zoom);
    expect(camera.position, position);
    await showPile(13);
    const middle = VectorDefinition(0, 7);
    double checkHit() {
      final card = board.grid.children.whereType<GameCell>().singleWhere(
        (cell) => cell.definition == middle,
      );
      final center = card.exposedStrip!.center;
      final point = card.position + Vector2(center.dx, center.dy);
      final hits = board.grid.componentsAtPoint(point).whereType<GameCell>();
      expect(hits.map((cell) => cell.definition), [middle]);
      expect(card.exposedStrip!.height, closeTo(card.height * .46, .001));
      return board.camera.localToGlobal(point).y;
    }

    await tester.pump(const Duration(milliseconds: 40));
    final moving = checkHit();
    final intermediate = camera.zoom;
    expect(intermediate, lessThan(zoom));
    await tester.pump(const Duration(milliseconds: 200));
    expect(checkHit(), lessThan(moving));
    final expanded = camera.zoom;
    expect(expanded, lessThan(intermediate));
    await showPile(1);
    await tester.pump(const Duration(milliseconds: 40));
    expect(camera.zoom, inExclusiveRange(expanded, zoom));
    await tester.pump(const Duration(milliseconds: 250));
    expect(camera.zoom, zoom);
    expect(camera.position, position);
    board.setZoom(1.25);
    await tester.pump(const Duration(milliseconds: 16));
    final manual = camera.position.clone();
    await showPile(13);
    await tester.pump(const Duration(milliseconds: 250));
    expect(camera.zoom, 1.25);
    expect(camera.position, manual);
  });

  testWidgets('fitted board stays in place when opening and closing the hand', (
    tester,
  ) async {
    final board = await _openBoard(tester);
    board.bloc.add(
      TableBoundsChanged(
        '',
        minCell: const VectorDefinition(-2, -3),
        maxCell: const VectorDefinition(7, 6),
      ),
    );
    board.bloc.add(
      const ToolbarUpdated(
        GameToolbar(
          actions: [ToolbarAction(id: 'test', label: 'Test')],
        ),
      ),
    );
    for (
      var i = 0;
      i < 100 && board.bloc.state.world.toolbar.actions.isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    final camera = board.camera;
    final hand = camera.viewport.children.whereType<GameHand>().single;
    final initialZoom = camera.viewfinder.zoom;
    final initialPosition = camera.viewfinder.position;
    expect(initialZoom, closeTo((hand.y - 8 - 80) / 1280, 0.001));
    expect(camera.localToGlobal(Vector2(-256, -384)).y, closeTo(80, 0.001));
    for (final show in [true, false]) {
      board.bloc.add(HandChanged(show: show));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(hand.isShowing, show);
      expect(camera.viewfinder.zoom, initialZoom);
      expect(camera.viewfinder.position, initialPosition);
      expect(camera.localToGlobal(Vector2(1024, 896)).y, lessThan(hand.y));
    }

    final pan = await tester.startGesture(
      _boardOrigin + const Offset(300, 180),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await pan.moveBy(const Offset(35, 0));
    await pan.up();
    await tester.pump(const Duration(milliseconds: 16));
    expect(camera.localToGlobal(Vector2(384, 0)).x, closeTo(335, 0.01));
    expect(camera.viewfinder.zoom, initialZoom);

    board.setZoom(0.75);
    camera.viewfinder.position = Vector2(384, 596);
    await tester.pump(const Duration(milliseconds: 16));
    final lastRow = camera.localToGlobal(Vector2(448, 832));
    await tester.tapAt(_boardOrigin + lastRow.toOffset());
    await tester.pump(const Duration(milliseconds: 350));
    // Wait for the cell event to finish processing in the server queue.
    board.bloc.add(const ToolbarUpdated(GameToolbar()));
    for (
      var i = 0;
      i < 80 && board.bloc.state.world.toolbar.actions.isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(board.bloc.state.selectedCell, const VectorDefinition(3, 6));
    expect(
      camera.localToGlobal(Vector2(448, 896)).y,
      lessThanOrEqualTo(hand.y + 0.001),
    );
    expect(camera.viewfinder.zoom, 0.75);
    expect(board.settingsCubit.state.zoom, 1);
  });

  testWidgets('a distant camera jump only loads cells in the viewport', (
    tester,
  ) async {
    final board = await _openBoard(tester);
    board.camera.viewfinder.position.setValues(128 * 40, -128 * 35);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final visible = board.grid.viewport;
    final cells = board.grid.children.whereType<GameCell>();
    expect(cells, isNotEmpty);
    expect(cells.every((cell) => cell.toRect().overlaps(visible)), isTrue);
    expect(cells.length, (visible.width / 128) * (visible.height / 128));
  });

  const source = VectorDefinition(1, 1);
  const target = VectorDefinition(2, 1);
  const active = GameToolbar(
    editable: false,
    boardHints: BoardHints(
      names: ['move'],
      moves: [
        [1, 1, 0, 2, 1, 0],
      ],
    ),
  );
  final die = GameObject(ItemLocation('core', 'd6'), variation: '6');
  final start = _boardOrigin + const Offset(192, 192);
  final end = _boardOrigin + const Offset(320, 192);
  Future<BoardGame> openWithDie(WidgetTester tester) => _openBoard(
    tester,
    table: const GameTable().copyWith.cellsBox(
      content: {
        source: TableCell(objects: [die]),
      },
    ),
  );

  testWidgets('sandbox rotates the selected cell and keeps the board usable', (
    tester,
  ) async {
    final board = await _openBoard(tester, controls: true);
    Future<void> frames() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    final right = find.byTooltip('Rotate cell 90° right');
    expect(right, findsNothing);
    await tester.tapAt(start);
    await frames();
    expect(board.bloc.state.selectedCell, source);
    expect(find.text('0°'), findsOneWidget);
    for (final (button, turns) in [
      (find.byTooltip('Rotate cell 90° left'), 3),
      (find.byTooltip('Rotate cell 180°'), 1),
      (right, 2),
    ]) {
      await tester.tap(button);
      await frames();
      expect(board.bloc.state.table.getCell(source).quarterTurns, turns);
      expect(board.bloc.state.selectedCell, source);
      expect(find.text('${90 * turns}°'), findsWidgets);
    }
    await tester.tapAt(end);
    await frames();
    expect(board.bloc.state.selectedCell, target);
    expect(find.text('0°'), findsOneWidget);
    expect(board.bloc.state.table.getCell(source).quarterTurns, 2);
    // A rapid second touch opens the sandbox context menu.
    await tester.pump(kDoubleTapTimeout);
    await tester.tapAt(end);
    await frames();
    expect(right, findsNothing);
    board.bloc.add(const ToolbarUpdated(active));
    await frames();
    await tester.tapAt(start);
    await frames();
    expect(right, findsNothing);
  });

  testWidgets('a quick second tap releases a scripted selection', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    board.bloc.add(const ToolbarUpdated(active));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tapAt(start);
    await tester.pump(const Duration(milliseconds: 100));
    expect(board.bloc.state.selectedCell, source);
    await tester.tapAt(start);
    await tester.pump(kDoubleTapMinTime);
    expect(board.bloc.state.selectedCell, isNull);
    expect(board.targetMarker(target), isNull);
    expect(board.contextMenuController.isShown, isFalse);
  });

  testWidgets('hover borders clear on press and when leaving the board', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    board.bloc.add(const ToolbarUpdated(active));
    await tester.pump(const Duration(milliseconds: 16));
    final cell = board.grid.children.whereType<GameCell>().singleWhere(
      (c) => c.definition == source,
    );
    final border = cell.children.whereType<NineTileBoxComponent>().single;
    Future<void> animate() async {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 250));
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(start);
    await animate();
    expect(border.opacity, 1);
    await mouse.moveTo(const Offset(20, 20));
    await animate();
    expect(border.opacity, 0);

    await mouse.moveTo(start);
    await animate();
    expect(border.opacity, 1);
    // A script can handle the press without changing the cell contents.
    await mouse.down(start);
    await animate();
    expect(border.opacity, 0);
    await mouse.cancel();
    await mouse.removePointer();
  });

  testWidgets('a new turn clears the old selection and move targets', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    board.bloc.add(const ToolbarUpdated(active));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tapAt(start);
    await tester.pump(const Duration(milliseconds: 16));
    expect(board.targetMarker(target), 'move');

    final refreshed = GameToolbarMapper.fromJson(active.toJson()).copyWith(
      actions: [const ToolbarAction(id: 'draw', label: 'Offer draw')],
    );
    board.bloc.add(ToolbarUpdated(refreshed));
    await tester.pump(const Duration(milliseconds: 16));
    expect(board.bloc.state.selectedCell, source);
    expect(board.bloc.state.showHand, isTrue);

    board.bloc.add(
      const ToolbarUpdated(
        GameToolbar(editable: false, boardHints: BoardHints(moves: [])),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(board.bloc.state.selectedCell, isNull);
    expect(board.bloc.state.showHand, isFalse);
    board.bloc.add(const ToolbarUpdated(active));
    await tester.pump(const Duration(milliseconds: 16));
    expect(board.targetMarker(target), isNull);
  });

  testWidgets('a drag temporarily replaces only the scripted tap hints', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    const previous = VectorDefinition(0, 0);
    const oldTarget = VectorDefinition(1, 0);
    const indicator = VectorDefinition(2, 0);
    const unrelated = VectorDefinition(3, 0);
    board.bloc.add(
      const ToolbarUpdated(
        GameToolbar(
          editable: false,
          boardHints: BoardHints(
            names: ['selection', 'move', 'check'],
            markers: [0, 0, 0, 1, 0, 1, 2, 0, 2, 3, 0, 1],
            moves: [
              [0, 0, 0, 1, 0, 1],
              [1, 1, 0, 2, 1, 1],
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(board.hintMarker(previous), 'selection');
    expect(board.hintMarker(oldTarget), 'move');
    final drag = await tester.startGesture(start);
    await drag.moveTo(end);
    await tester.pump(const Duration(milliseconds: 16));
    expect(board.hintMarker(previous), isNull);
    expect(board.hintMarker(oldTarget), isNull);
    expect(board.hintMarker(indicator), 'check');
    expect(board.hintMarker(unrelated), 'move');
    expect(board.targetMarker(target), 'move');
    await drag.cancel();
    await tester.pump(kDoubleTapMinTime);
    expect(board.hintMarker(previous), 'selection');
    expect(board.hintMarker(oldTarget), 'move');
    expect(board.targetMarker(target), isNull);
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets(
      'a ${kind.name} tap selects immediately and keeps context menus',
      (tester) async {
        final board = await openWithDie(tester);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.tapAt(start, kind: kind);
        await tester.pump(const Duration(milliseconds: 16));
        expect(board.bloc.state.selectedCell, source);
        expect(board.bloc.state.showHand, isTrue);
        expect(board.contextMenuController.isShown, isFalse);

        await tester.pump(const Duration(milliseconds: 100));
        await tester.tapAt(
          start,
          kind: kind,
          buttons: kind == PointerDeviceKind.mouse
              ? kSecondaryButton
              : kPrimaryButton,
        );
        await tester.pump();
        expect(board.contextMenuController.isShown, isTrue);
        expect(board.bloc.state.selectedCell, source);
        board.contextMenuController.remove();
        await tester.pump(kDoubleTapMinTime);
      },
    );

    testWidgets('scripted targets restrict ${kind.name} drags and taps', (
      tester,
    ) async {
      final board = await openWithDie(tester);
      const locked = GameToolbar(
        editable: false,
        boardHints: BoardHints(moves: []),
      );
      Future<void> toolbar(GameToolbar controls) async {
        board.bloc.add(ToolbarUpdated(controls));
        await tester.pump(const Duration(milliseconds: 16));
      }

      await toolbar(locked);
      final camera = board.camera.viewfinder.position.clone();
      final blocked = await tester.startGesture(start, kind: kind);
      await blocked.moveTo(end);
      await tester.pump();
      expect(board.dragging, isNull);
      await blocked.up();
      expect(board.camera.viewfinder.position, camera);
      await toolbar(active);
      final drag = await tester.startGesture(start, kind: kind);
      await drag.moveTo(end);
      await tester.pump();
      expect(board.targetMarker(target), 'move');
      expect(board.targetMarker(VectorDefinition.zero), isNull);
      await toolbar(locked);
      await drag.up();
      await tester.pump();
      expect(board.preview, isNull);
      expect(board.bloc.state.table.getCell(source).objects, [die]);

      await toolbar(active);
      await tester.tapAt(start, kind: kind);
      await tester.pump(const Duration(milliseconds: 16));
      expect(board.bloc.state.showHand, isTrue);
      expect(board.targetMarker(target), 'move');
      await tester.tapAt(end, kind: kind);
      expect(board.preview?.to, target);
      for (var i = 0; i < 80 && board.preview != null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(board.preview, isNull);
      expect(board.bloc.state.table.getCell(target).objects, [die]);
      expect(board.bloc.state.showHand, isFalse);
      await tester.pump(kDoubleTapMinTime);
    });

    testWidgets('direct ${kind.name} drag survives a toolbar refresh', (
      tester,
    ) async {
      final board = await openWithDie(tester);
      board.bloc.add(const ToolbarUpdated(active));
      await tester.pump(const Duration(milliseconds: 16));
      final drag = await tester.startGesture(start, kind: kind);
      await drag.moveTo(start + const Offset(45, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(board.dragging, (source, 0));
      expect(board.bloc.state.showHand, isFalse);

      // Another action changes while the player is still holding the piece.
      final refreshed = GameToolbarMapper.fromJson(active.toJson()).copyWith(
        actions: [const ToolbarAction(id: 'draw', label: 'Offer draw')],
      );
      board.bloc.add(ToolbarUpdated(refreshed));
      await tester.pump(const Duration(milliseconds: 16));
      await drag.moveTo(end);
      await tester.pump(const Duration(milliseconds: 16));
      expect(board.targetMarker(target), 'move');
      await drag.up();
      expect(board.preview?.to, target);
      await tester.pump(const Duration(milliseconds: 100));
      expect(board.bloc.state.showHand, isFalse);
    });

    testWidgets('a single piece drags directly with ${kind.name}', (
      tester,
    ) async {
      final board = await openWithDie(tester);
      await tester.pump(const Duration(milliseconds: 16));
      final camera = board.camera.viewfinder.position.clone();
      final cancelled = await tester.startGesture(start, kind: kind);
      await cancelled.moveTo(end);
      if (kind == PointerDeviceKind.touch) {
        final second = await tester.startGesture(end + const Offset(0, 100));
        await second.cancel();
        await cancelled.up();
      } else {
        await cancelled.cancel();
      }
      await tester.pump(const Duration(milliseconds: 16));
      expect(board.bloc.state.table.getCell(source).objects, [die]);

      final drag = await tester.startGesture(start, kind: kind);
      await drag.moveTo(start + const Offset(64, 0));
      await drag.moveTo(end);
      await drag.up();
      await tester.pump(const Duration(milliseconds: 100));
      for (
        var i = 0;
        i < 80 && board.bloc.state.table.getCell(target).isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(board.bloc.state.table.getCell(source).objects, isEmpty);
      expect(board.bloc.state.table.getCell(target).objects, [die]);
      expect(board.camera.viewfinder.position, camera);
      expect(board.bloc.state.showHand, isFalse);
    });
  }

  testWidgets('right and middle drags pan from a piece without picking it up', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    final view = board.camera.viewfinder;
    for (final button in [kSecondaryMouseButton, kMiddleMouseButton]) {
      final before = view.position.clone();
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: button,
      );
      await gesture.moveBy(const Offset(20, 10));
      await gesture.moveBy(const Offset(12, 6));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(view.position, before - Vector2(32, 16));
      expect(board.bloc.state.table.getCell(source).objects, [die]);
      expect(board.contextMenuController.isShown, isFalse);
      expect(board.bloc.state.showHand, isFalse);
    }
  });

  testWidgets('double clicking with the mouse never opens a context menu', (
    tester,
  ) async {
    final board = await _openBoard(tester);
    await tester.tapAt(start, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    expect(board.bloc.state.showHand, isTrue);
    await tester.tapAt(start, kind: PointerDeviceKind.mouse);
    await tester.pump(kDoubleTapMinTime);
    expect(board.bloc.state.showHand, isFalse);
    expect(board.contextMenuController.isShown, isFalse);
  });

  testWidgets('rapid touches on neighboring cells remain separate taps', (
    tester,
  ) async {
    final board = await _openBoard(tester);
    final left = _boardOrigin + const Offset(245, 192);
    final right = _boardOrigin + const Offset(267, 192);
    for (final (point, cell) in [
      (left, source),
      (right, target),
      (left, source),
    ]) {
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 80));
      expect(board.bloc.state.selectedCell, cell);
      expect(board.contextMenuController.isShown, isFalse);
    }
    await tester.pump(kDoubleTapTimeout);
    await tester.tapAt(left);
    await tester.pump(kDoubleTapMinTime);
    expect(board.bloc.state.showHand, isFalse);
    expect(board.contextMenuController.isShown, isFalse);
  });

  testWidgets('a second finger switches a piece drag to a two-finger pan', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    final view = board.camera.viewfinder;
    final before = view.position.clone();
    final first = await tester.startGesture(start);
    await first.moveBy(const Offset(64, 0));
    final second = await tester.startGesture(
      _boardOrigin + const Offset(256, 312),
    );
    for (var i = 0; i < 10; i++) {
      await first.moveBy(const Offset(8, 0));
      await second.moveBy(const Offset(8, 0));
    }
    await tester.pump(const Duration(milliseconds: 16));
    expect(view.zoom, closeTo(1, 0.001));
    expect(view.position.x, closeTo(before.x - 80, 0.01));
    expect(view.position.y, closeTo(before.y, 0.01));
    await second.up();
    await first.moveBy(const Offset(48, 0));
    await first.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(view.position.x, closeTo(before.x - 80, 0.01));
    expect(board.bloc.state.table.getCell(source).objects, [die]);
    expect(board.bloc.state.showHand, isFalse);
  });

  Future<GameHand> openHand(
    WidgetTester tester,
    BoardGame board,
    PointerDeviceKind kind,
  ) async {
    final hand = board.camera.viewport.children.whereType<GameHand>().single;
    await tester.tapAt(start, kind: kind);
    for (var i = 0; i < 30 && hand.children.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(board.bloc.state.showHand, isTrue);
    return hand;
  }

  testWidgets('double tapping a hand item still opens its menu', (
    tester,
  ) async {
    final board = await openWithDie(tester);
    final hand = await openHand(tester, board, PointerDeviceKind.touch);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    final item = hand.children.whereType<HandItem>().single;
    final point = _boardOrigin + item.absoluteCenter.toOffset();
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 100));
    expect(board.contextMenuController.isShown, isFalse);
    await tester.tapAt(point);
    await tester.pump();
    expect(board.contextMenuController.isShown, isTrue);
    board.contextMenuController.remove();
    await tester.pump(kDoubleTapMinTime);
  });

  testWidgets(
    'a single item stays open across slow frames and unrelated world updates',
    (tester) async {
      final board = await openWithDie(tester);
      final hand = await openHand(tester, board, PointerDeviceKind.mouse);
      final item = hand.children.whereType<HandItem>().single;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 160));
      }
      expect(item.position, item.targetPosition);
      expect(item.width, item.targetWidth);
      final state = board.bloc.state;
      final copied = state.copyWith.world.info(
        packs: [...state.info.packs],
        teams: {...state.info.teams},
      );
      expect(hand.listenWhen(state, copied), isFalse);
      expect(
        hand.listenWhen(
          state,
          copied.copyWith.world.table.cellsBox(content: {}),
        ),
        isTrue,
      );
      await tester.tapAt(start, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(board.bloc.state.showHand, isFalse);
    },
  );

  testWidgets(
    'touch pulls an item up immediately but a sideways swipe never drops it',
    (tester) async {
      final board = await openWithDie(tester);
      final hand = await openHand(tester, board, PointerDeviceKind.touch);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 64));
      }
      final item = hand.children.whereType<HandItem>().single;
      final point = _boardOrigin + item.absoluteCenter.toOffset();
      final swipe = await tester.startGesture(point);
      await swipe.moveBy(const Offset(55, 0));
      await swipe.moveBy(const Offset(55, 0));
      await swipe.moveTo(end);
      await swipe.up();
      await tester.pump(const Duration(milliseconds: 100));
      expect(board.bloc.state.table.getCell(source).objects, [die]);
      final drag = await tester.startGesture(point);
      await drag.moveBy(const Offset(0, -55));
      await drag.moveBy(const Offset(0, -55));
      await drag.moveTo(end);
      await drag.up();
      expect(CameraComponent.currentCameras, isEmpty);
      for (
        var i = 0;
        i < 80 && board.bloc.state.table.getCell(target).isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(board.bloc.state.table.getCell(target).objects, [die]);
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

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
