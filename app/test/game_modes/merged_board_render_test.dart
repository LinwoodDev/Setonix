import 'dart:io';
import 'dart:async';
import 'dart:math' show pi;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flame/game.dart';
import 'package:flame/components.dart';
import 'package:material_ui/material_ui.dart' hide TableCell;
import 'package:flutter/gestures.dart' show kDoubleTapMinTime;
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/board/cell.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/helpers/asset.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _World extends Bloc<PlayableWorldEvent, ClientWorldState>
    implements WorldBloc {
  _World(super.initialState);
  final inputs = <WorldEvent>[];
  @override
  Future<void> process(WorldEvent event) async => inputs.add(event);

  void project(WorldState world) => emit(state.copyWith(world: world));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Assets extends GameAssetManager {
  final SetonixData pack;
  Completer<void>? delayFigures;
  @override
  Future<Sprite?> loadFigureSprite(
    ItemLocation location, [
    String? variation,
  ]) async {
    await delayFigures?.future;
    return super.loadFigureSprite(location, variation);
  }

  _Assets(this.pack) : super(fileSystem: SetonixFileSystem());
  @override
  Iterable<MapEntry<String, SetonixData>> get packs => [MapEntry('core', pack)];
  @override
  SetonixData? getPack(String key) => key == 'core' ? pack : null;
  @override
  bool hasPack(String key) => key == 'core';
  @override
  Uint8List? getTextureFromLocation(ItemLocation location) =>
      pack.getTexture(location.id);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

WorldState _withStackEdge(WorldState world, FigureEdge edge) =>
    world.copyWith.toolbar.boardHints!.stacks!(startEdge: edge);

Future<(_World, BoardGame, GlobalKey)> _renderBoard(
  WidgetTester tester,
  WorldState world,
  _Assets assets, {
  Size size = const Size(1100, 700),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final settings = SettingsCubit(await SharedPreferences.getInstance());
  final network = NetworkService(settings);
  final multiplayer = MultiplayerCubit(network);
  final bloc = _World(
    ClientWorldState(
      world: world,
      multiplayer: multiplayer,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      assetManager: assets,
    ),
  );
  addTearDown(() async {
    await bloc.close();
    await multiplayer.close();
    network.dispose();
    await settings.close();
  });
  final game = BoardGame(
    bloc: bloc,
    settingsCubit: settings,
    contextMenuController: ContextMenuController(),
    onEscape: () {},
    onChat: () {},
  );
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: key,
        child: game.listenForPointerInput(GameWidget(game: game)),
      ),
    ),
  );
  await _frames(tester);
  return (bloc, game, key);
}

void main() {
  test('the chess deck spawns a movable board on the default table', () async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    final deck = assets.getDeck(ItemLocation('core', 'chess'))!;
    final board = deck.boards.single;
    final world = WorldState(data: SetonixData.empty());
    final origin = const VectorDefinition(-3, 5) + board.position;
    final request = BoardsSpawnRequest.fromLocal(
      world.tableName,
      origin,
      ItemLocation('core', board.name),
    );
    final response = await processClientEvent(
      request,
      world.id,
      world,
      assetManager: assets,
    );
    expect(response, isA<UpdateServerResponse>());
    final event =
        (response as UpdateServerResponse).main!.data as BoardTilesSpawned;
    expect(event.tiles, hasLength(100));
    final placed = processServerEvent(event, world, signature: const []).state!;
    expect(placed.table.getCell(origin).tiles.single.asset.id, 'chess');
    expect(
      isValidClientEvent(
        BoardMoveRequest(
          world.tableName,
          origin,
          const VectorDefinition(10, 10),
          0,
        ),
        world.id,
        placed,
        assetManager: assets,
      ),
      isTrue,
    );
  });

  testWidgets('merged hands keep one continuous background after hits', (
    tester,
  ) async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    var world = WorldState(
      data: SetonixData.empty(),
      info: GameInfo(packs: ['core']),
    );
    WorldState apply(ServerWorldEvent event) =>
        processServerEvent(event, world, signature: const []).state!;
    world = apply(
      TableBoundsChanged(
        '',
        minCell: const VectorDefinition(0, 0),
        maxCell: const VectorDefinition(5, 1),
      ),
    );
    world = apply(
      CellMergeStrategyChanged(
        GlobalVectorDefinition('', 0, 1),
        const DistributeCellMergeStrategy(
          maxCards: 52,
          fillVariableSpace: true,
        ),
        span: 6,
      ),
    );
    List<GameObject> hand(int count) => [
      for (final rank in [
        'club-queen',
        'club-3',
        'heart-2',
        'diamond-9',
      ].take(count))
        GameObject(ItemLocation('core', 'cards'), variation: rank),
    ];
    world = apply(ObjectsChanged(GlobalVectorDefinition('', 0, 1), hand(2)));
    final (bloc, game, key) = await _renderBoard(tester, world, assets);
    // Hold image loading while another hit arrives to reproduce overlapping
    // projections, which used to append obsolete cards to the latest hand.
    final delayed = assets.delayFigures = Completer<void>();
    world = apply(ObjectsChanged(GlobalVectorDefinition('', 0, 1), hand(3)));
    bloc.project(world);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    world = apply(ObjectsChanged(GlobalVectorDefinition('', 0, 1), hand(4)));
    bloc.project(world);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    assets.delayFigures = null;
    delayed.complete();
    await _frames(tester);
    final handCell = game.grid.children.whereType<GameCell>().singleWhere(
      (cell) => cell.position == Vector2(0, 128),
    );
    expect(handCell.children.whereType<SpriteComponent>(), hasLength(4));
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = (await tester.runAsync(() => boundary.toImage()))!;
    final bytes = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final pixels = bytes!.buffer.asUint8List();
    List<int> pixel(Vector2 point) {
      final offset = (point.y.round() * image.width + point.x.round()) * 4;
      return pixels.sublist(offset, offset + 4);
    }

    // The hand's right margin must have the same texture as the row above.
    expect(
      pixel(game.camera.localToGlobal(Vector2(597, 192))),
      pixel(game.camera.localToGlobal(Vector2(597, 64))),
    );
    expect(
      pixel(game.camera.localToGlobal(Vector2(597, 192))),
      isNot([51, 60, 87, 255]),
    );
    image.dispose();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'only configured faces use compact art on the same sprite sheet',
    (tester) async {
      final core = SetonixData.fromData(
        File('assets/pack.stnx').readAsBytesSync(),
      );
      final deck = core.getFigure('cards')!;
      expect(deck.stackArt, isNotNull);
      for (final edge in FigureEdge.values) {
        expect(
          deck.stackArt!.patchesFor(deck.variations['heart-ace'], edge: edge),
          isNotEmpty,
        );
      }
      // Keep the stock asset ID for the unstyled deck and give the configured
      // deck a new ID. Neither the name nor the dimensions imply a layout.
      final assets = _Assets(
        core
            .setFigure('other', deck)
            .setFigure('cards', deck.copyWith(stackArt: null)),
      );
      final table =
          GameTable(
            minCell: VectorDefinition.zero,
            maxCell: const VectorDefinition(1, 1),
          ).copyWith.cellsBox(
            content: {
              for (var x = 0; x < 2; x++)
                for (var y = 0; y < 2; y++)
                  VectorDefinition(x, y): TableCell(
                    objects: [
                      GameObject(
                        ItemLocation('core', x == 0 ? 'cards' : 'other'),
                        variation: 'heart-ace',
                      ),
                    ],
                  ),
            },
          );
      final world = WorldState(
        data: SetonixData.empty(),
        table: table,
        toolbar: const GameToolbar(
          boardHints: BoardHints(
            stacks: StackedCellMergeStrategy(
              firstRow: 0,
              lastRow: 1,
              visiblePercentage: 46,
            ),
          ),
        ),
      );
      final (_, game, key) = await _renderBoard(tester, world, assets);
      expect(game.bloc.state.table.background, isNull);
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      final bytes = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      final pixels = bytes!.buffer.asUint8List();
      List<int> rank(int x, int y) {
        final position =
            game.grid.layout!.strips[VectorDefinition(x, y)]!.topLeft;
        final p = game.camera.localToGlobal(
          Vector2(position.dx + 66, position.dy + 22),
        );
        final offset = (p.y.floor() * image.width + p.x.floor()) * 4;
        return pixels.sublist(offset, offset + 4);
      }

      // The full-size ace has a red top center. Compact art moves that
      // index to the left only while another card covers its lower edge.
      expect(rank(0, 0), rank(0, 1));
      expect(rank(1, 1), rank(0, 1));
      expect(rank(1, 0), isNot(rank(1, 1)));
      image.dispose();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('free play stacks extend left and up from the playable card', (
    tester,
  ) async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    const origin = VectorDefinition(2, 2);
    final deck = ItemLocation('core', 'cards');
    final cards = [
      for (final rank in ['ace', '2', '3', '4', '5'])
        GameObject(deck, variation: 'heart-$rank'),
    ];
    var world = WorldState(
      data: SetonixData.empty(),
      info: GameInfo(packs: ['core']),
      table: const GameTable(
        minCell: VectorDefinition.zero,
        maxCell: origin,
      ).copyWith.cellsBox(content: {origin: TableCell(objects: cards)}),
    );
    final (bloc, game, _) = await _renderBoard(tester, world, assets);
    GameCell stack() => game.grid.children.whereType<GameCell>().singleWhere(
      (c) => c.definition == origin,
    );
    Vector2 center(VectorDefinition position) =>
        Vector2(position.x + 0.5, position.y + 0.5)
          ..multiply(game.grid.cellSize);
    Future<void> tap(VectorDefinition at, VectorDefinition expected) async {
      bloc.inputs.clear();
      await tester.tapAt(game.camera.localToGlobal(center(at)).toOffset());
      await tester.pump(kDoubleTapMinTime);
      expect(bloc.inputs.whereType<CellSwitched>().single.cell, expected);
    }

    Future<void> merge(FigureEdge? edge) async {
      final event = CellMergeStrategyChanged(
        world.toGlobal(origin),
        edge == null
            ? null
            : StackedCellMergeStrategy(startEdge: edge, visiblePercentage: 50),
        span: edge == null ? 1 : 3,
      );
      expect(isValidServerEvent(event, world), isTrue);
      world = processServerEvent(event, world, signature: const []).state!;
      bloc.project(world);
      await _frames(tester);
    }

    final original = stack().toRect();
    const left = VectorDefinition(1, 2);
    const above = VectorDefinition(2, 1);
    for (final (edge, near, far, unused) in const [
      (FigureEdge.right, left, VectorDefinition(0, 2), above),
      (FigureEdge.bottom, above, VectorDefinition(2, 0), left),
    ]) {
      await merge(edge);
      expect(world.table.getParentCell(near), origin);
      expect(world.table.getParentCell(far), origin);
      expect(world.table.getParentCell(unused), unused);
      expect(world.table.getCell(origin).objects, cards);
      final sprites = stack().children.whereType<SpriteComponent>();
      expect(sprites, hasLength(cards.length));
      expect(sprites.last.absoluteCenter, center(origin));
      expect(sprites.first.absoluteCenter, center(far));
      expect(stack().toRect().bottomRight, original.bottomRight);
      await tap(origin, origin);
      await tap(near, origin);
      await tap(far, origin);
      await tap(unused, unused);
    }
    await merge(null);
    expect(stack().toRect(), original);
    expect(
      stack().children.whereType<SpriteComponent>().single.absoluteCenter,
      center(origin),
    );
    await tap(above, above);
    await tap(const VectorDefinition(2, 0), const VectorDefinition(2, 0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a merged stack rotates with its tiles inside a fixed cell', (
    tester,
  ) async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    final cards = ItemLocation('core', 'cards');
    final chess = ItemLocation('core', 'chess');
    final world = WorldState(
      data: SetonixData.empty(),
      info: GameInfo(packs: ['core']),
      table: const GameTable().copyWith.cellsBox(
        content: {
          VectorDefinition.zero: TableCell(
            tiles: [BoardTile(chess, VectorDefinition.zero)],
            objects: [
              for (final face in ['heart-ace', 'club-2', 'heart-3'])
                GameObject(cards, variation: face),
            ],
            merge: const StackedCellMergeStrategy(
              startEdge: FigureEdge.left,
              visiblePercentage: 50,
            ),
          ),
          const VectorDefinition(1, 0): TableCell(
            tiles: [BoardTile(chess, const VectorDefinition(1, 0))],
            merge: const MergedCellStrategy(VectorDefinition.zero),
          ),
        },
      ),
    );
    final (bloc, game, _) = await _renderBoard(tester, world, assets);
    final cell = game.grid.children.whereType<GameCell>().singleWhere(
      (c) => c.definition == VectorDefinition.zero,
    );
    final sprites = cell.children.whereType<SpriteComponent>();
    expect(sprites, hasLength(5));
    expect(sprites.first.position, Vector2(64, 64));
    final rotated = processServerEvent(
      CellRotated(GlobalVectorDefinition('', 0, 0)),
      world,
      signature: const [],
    ).state!;
    bloc.project(rotated);
    await _frames(tester);
    expect(cell.position, Vector2.zero());
    expect(cell.size, Vector2(256, 128));
    expect(cell.angle, 0);
    expect(cell.containsLocalPoint(Vector2(245, 100)), isTrue);
    final frame = cell.children.whereType<NineTileBoxComponent>().single;
    expect(frame.size, cell.size);
    expect(frame.angle, 0);
    // Both tile centres and all three card centres turn as one unit.
    expect(sprites.map((s) => s.y), [32, 96, 96, 64, 32]);
    for (final sprite in sprites) {
      expect(sprite.x, 128);
      expect(sprite.angle, closeTo(pi / 2, 0.001));
      expect(sprite.size, Vector2.all(64));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'drag retains the source angle and drop uses the empty cell angle',
    (tester) async {
      final assets = _Assets(
        SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
      );
      const source = VectorDefinition.zero, target = VectorDefinition(1, 0);
      final world = WorldState(
        data: SetonixData.empty(),
        info: GameInfo(packs: ['core']),
        table: const GameTable().copyWith.cellsBox(
          content: {
            source: TableCell(
              quarterTurns: 1,
              objects: [
                GameObject(ItemLocation('core', 'cards'), variation: 'club-5'),
              ],
            ),
            target: TableCell(quarterTurns: 2),
          },
        ),
        toolbar: const GameToolbar(
          boardHints: BoardHints(
            names: ['move'],
            moves: [
              [0, 0, 0, 1, 0, 0],
            ],
          ),
        ),
      );
      final (bloc, game, _) = await _renderBoard(tester, world, assets);
      Offset point(double x) =>
          game.camera.localToGlobal(Vector2(x, 64)).toOffset();
      final drag = await tester.startGesture(point(64));
      await drag.moveTo(point(192));
      await tester.pump(const Duration(milliseconds: 16));
      final ghost = game.grid
          .descendants()
          .whereType<SpriteComponent>()
          .singleWhere((sprite) => sprite.parent is! GameCell);
      expect(ghost.angle, closeTo(pi / 2, 0.001));
      await drag.up();
      await tester.pump(kDoubleTapMinTime);
      expect(game.preview?.to, target);
      final moved = processServerEvent(
        bloc.inputs.whereType<ObjectsMoved>().single,
        world,
        signature: const [],
      ).state!;
      bloc.project(moved);
      await _frames(tester);
      expect(game.preview, isNull);
      final landed = game.grid.children.whereType<GameCell>().singleWhere(
        (c) => c.definition == target,
      );
      final card = landed.children.whereType<SpriteComponent>().single;
      expect(card.angle, closeTo(pi, 0.001));
      expect(card.position, Vector2.all(64));
      expect(moved.table.getCell(source).quarterTurns, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('changing the stack edge preserves taps and run drags', (
    tester,
  ) async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    const stock = VectorDefinition.zero;
    const king = VectorDefinition(0, 1);
    const queen = VectorDefinition(0, 2);
    const empty = VectorDefinition(1, 1);
    final cards = ItemLocation('core', 'cards');
    final world = WorldState(
      data: SetonixData.empty(),
      info: GameInfo(packs: ['core']),
      table: const GameTable(minCell: stock, maxCell: VectorDefinition(1, 3))
          .copyWith
          .cellsBox(
            content: {
              stock: TableCell(objects: [GameObject(cards, hidden: true)]),
              king: TableCell(
                objects: [GameObject(cards, variation: 'heart-king')],
              ),
              queen: TableCell(
                objects: [GameObject(cards, variation: 'spade-queen')],
              ),
            },
          ),
      toolbar: const GameToolbar(
        editable: false,
        boardHints: BoardHints(
          stacks: StackedCellMergeStrategy(
            firstRow: 1,
            lastRow: 3,
            visiblePercentage: 46,
          ),
          names: ['move'],
          moves: [
            [0, 1, 0, 1, 1, 0],
          ],
        ),
      ),
    );
    final (bloc, game, key) = await _renderBoard(tester, world, assets);
    GameCell cell(VectorDefinition address) => game.grid.children
        .whereType<GameCell>()
        .singleWhere((c) => c.definition == address);
    Offset screen(Offset point) =>
        game.camera.localToGlobal(Vector2(point.dx, point.dy)).toOffset();

    // The red king must remain readable in its exposed strip. Neither the
    // black queen nor the felt can provide any red pixels there.
    Future<bool> kingVisible(Rect strip) async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = (await tester.runAsync(() => boundary.toImage()))!;
      final bytes = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      final pixels = bytes!.buffer.asUint8List();
      final width = image.width;
      image.dispose();
      final rect = Rect.fromPoints(
        screen(strip.topLeft),
        screen(strip.bottomRight),
      );
      for (var y = rect.top.ceil(); y < rect.bottom.floor(); y += 2) {
        for (var x = rect.left.ceil(); x < rect.right.floor(); x += 2) {
          final offset = (y * width + x) * 4;
          if (pixels[offset] > pixels[offset + 1] + 70) return true;
        }
      }
      return false;
    }

    expect(game.grid.layout!.strategy.startEdge, FigureEdge.top);
    // Reuse the same board so stale positions or hit regions from the
    // previous direction would select the wrong card.
    for (final (edge, axis) in const [
      (FigureEdge.bottom, Offset(0, -1)),
      (FigureEdge.right, Offset(-1, 0)),
      (FigureEdge.left, Offset(1, 0)),
      (FigureEdge.top, Offset(0, 1)),
    ]) {
      bloc.project(_withStackEdge(world, edge));
      await _frames(tester);
      final layout = game.grid.layout!;
      expect(layout.strategy.startEdge, edge);
      final strip = layout.strips[king]!;
      final first = cell(king), last = cell(queen);
      final origin = first.position.toOffset();
      final delta = last.position.toOffset() - origin;
      final step = strip.shortestSide;
      expect(first.isCovered, isTrue);
      expect(last.isCovered, isFalse);
      expect(step, inExclusiveRange(0, first.width));
      expect((origin - layout.cardOrigin(strip)).distance, lessThan(0.001));
      expect((delta - axis * step).distance, lessThan(0.001));
      final header = origin - cell(stock).position.toOffset();
      expect(header.distance, greaterThanOrEqualTo(first.width));
      expect((header - axis * header.distance).distance, lessThan(0.001));
      final visible = first.toRect().center - axis * ((first.width - step) / 2);
      expect((visible - strip.center).distance, lessThan(0.001));
      expect(layout.strips[queen]!.width, closeTo(last.width, 0.001));
      expect(layout.strips[queen]!.height, closeTo(last.height, 0.001));
      expect(await kingVisible(strip), isTrue, reason: edge.name);

      bloc.inputs.clear();
      await tester.tapAt(screen(visible));
      await tester.tapAt(screen(last.toRect().center));
      expect(bloc.inputs.whereType<CellSwitched>().map((e) => e.cell), [
        king,
        queen,
      ], reason: edge.name);
      final drag = await tester.startGesture(screen(visible));
      await drag.moveTo(screen(cell(empty).toRect().center));
      await tester.pump(const Duration(milliseconds: 16));
      expect(game.dragging, (king, 0));
      final ghosts = game.grid
          .descendants()
          .whereType<SpriteComponent>()
          .where((sprite) => sprite.parent is! GameCell)
          .toList();
      expect(ghosts, hasLength(2));
      final spacing = ghosts.last.position - ghosts.first.position;
      expect((spacing.toOffset() - delta).distance, lessThan(0.001));
      final lifted = (ghosts.first.parent! as PositionComponent).position
          .toOffset();
      expect(
        await kingVisible(strip.shift(lifted - origin)),
        isTrue,
        reason: edge.name,
      );
      expect(game.targetMarker(empty), 'move');
      await drag.up();
      await tester.pump(kDoubleTapMinTime);
      expect(bloc.inputs.whereType<ObjectsMoved>(), [
        ObjectsMoved('', [0], king, empty),
      ], reason: edge.name);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Klondike keeps ranks and suits selectable in long piles', (
    tester,
  ) async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    final deck = ItemLocation('core', 'cards');
    TableCell pile(String? face) => TableCell(
      objects: [GameObject(deck, hidden: face == null, variation: face)],
    );
    const columns = <List<String?>>[
      ['club-10', 'heart-9', 'club-8'],
      [],
      ['diamond-king', 'spade-queen'],
      [
        null,
        null,
        null,
        'spade-king',
        'diamond-queen',
        'club-jack',
        'heart-10',
        'spade-9',
        'heart-8',
        'spade-7',
        'diamond-6',
        'spade-5',
        'diamond-4',
        'spade-3',
        'diamond-2',
      ],
      [null, null, null, 'spade-4', 'heart-3', 'club-2', 'heart-ace'],
      [null, null, null, 'diamond-8'],
      [null, null, null, null, null, null, 'heart-10'],
    ];
    final table =
        GameTable(
          minCell: VectorDefinition.zero,
          maxCell: const VectorDefinition(6, 19),
          background: assets.pack.getMode('klondike')!.tables['']!.background,
        ).copyWith.cellsBox(
          content: {
            VectorDefinition.zero: pile(null),
            const VectorDefinition(1, 0): pile('heart-5'),
            const VectorDefinition(3, 0): pile('heart-ace'),
            const VectorDefinition(4, 0): pile('diamond'),
            const VectorDefinition(5, 0): pile('club-3'),
            const VectorDefinition(6, 0): pile('spade'),
            for (final (x, column) in columns.indexed)
              for (final (i, face) in column.indexed)
                VectorDefinition(x, i + 1): pile(face),
          },
        );
    final world = WorldState(
      data: SetonixData.empty(),
      table: table,
      info: GameInfo(
        packs: ['core'],
        gameMode: ItemLocation('core', 'klondike'),
      ),
      toolbar: const GameToolbar(
        editable: false,
        boardHints: BoardHints(
          stacks: StackedCellMergeStrategy(
            firstRow: 1,
            lastRow: 19,
            visiblePercentage: 46,
          ),
          moves: [],
        ),
      ),
    );
    final (bloc, game, key) = await _renderBoard(
      tester,
      world,
      assets,
      size: const Size(945, 663),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = (await tester.runAsync(() => boundary.toImage()))!;
    addTearDown(image.dispose);
    final pixels = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    expect(pixels.getUint32(0), 0x103e38ff);
    // Check each covered face in the longest column.
    for (var row = 4; row < 15; row++) {
      final address = VectorDefinition(3, row);
      final cell = game.grid.children.whereType<GameCell>().singleWhere(
        (c) => c.definition == address,
      );
      final strip = cell.exposedStrip!;
      Offset screen(Offset point) => game.camera
          .localToGlobal(cell.position + Vector2(point.dx, point.dy))
          .toOffset();
      final band = Rect.fromPoints(
        screen(strip.topLeft),
        screen(strip.bottomRight),
      );
      expect(band.height, greaterThan(28));
      expect(band.height / band.width, closeTo(.46, .001));
      // Both glyphs must have ink across several rows, clear of the border.
      for (final (left, right) in [(7, 17), (18, 25)]) {
        var inkRows = 0;
        for (
          var y = (band.top + band.height * .3).ceil();
          y < band.top + band.height * .82;
          y++
        ) {
          for (
            var x = (band.left + band.width * left / 32).ceil();
            x < band.left + band.width * right / 32;
            x++
          ) {
            final index = 4 * (y * image.width + x);
            if (pixels.getUint8(index + 1) < 105 &&
                (pixels.getUint8(index) > 140) == row.isOdd) {
              inkRows++;
              break;
            }
          }
        }
        expect(
          inkRows,
          greaterThanOrEqualTo(9),
          reason: 'Row $row glyph $left',
        );
      }
      await tester.tapAt(screen(strip.center));
      await tester.pump(kDoubleTapMinTime);
      expect(bloc.inputs.whereType<CellSwitched>().last.cell, address);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Klondike fans and overlapping runs keep their logical cells', (
    tester,
  ) async {
    final assets = _Assets(
      SetonixData.fromData(File('assets/pack.stnx').readAsBytesSync()),
    );
    final deck = ItemLocation('core', 'cards');
    TableCell pile(String? card) => TableCell(
      objects: [GameObject(deck, hidden: card == null, variation: card)],
    );
    const columns = <List<String?>>[
      [],
      [null, 'spade-king', 'heart-queen'],
      [null, null, 'heart-10'],
      [null, 'club-9', 'diamond-8', 'spade-7'],
      [null, null, null, null, 'diamond-jack'],
      [null, null, null, 'spade-5', 'heart-4'],
      [null, null, null, null, null, null, 'club-queen'],
    ];
    const waste = VectorDefinition(1, 0);
    const king = VectorDefinition(1, 2);
    const empty = VectorDefinition(0, 1);
    final table =
        GameTable(
          minCell: VectorDefinition.zero,
          maxCell: const VectorDefinition(6, 19),
          background: ItemLocation('core', 'grid'),
        ).copyWith.cellsBox(
          content: {
            VectorDefinition.zero: pile(null),
            waste: TableCell(
              objects: [
                for (final face in ['heart-ace', 'club-6', 'spade-4'])
                  GameObject(deck, variation: face),
              ],
            ),
            const VectorDefinition(3, 0): pile('heart'),
            const VectorDefinition(4, 0): pile('diamond-ace'),
            const VectorDefinition(5, 0): pile('club-2'),
            const VectorDefinition(6, 0): pile('spade-ace'),
            for (final (x, column) in columns.indexed)
              for (final (i, face) in column.indexed)
                VectorDefinition(x, i + 1): pile(face),
          },
        );
    final world = WorldState(
      data: SetonixData.empty(),
      table: table,
      info: GameInfo(
        packs: ['core'],
        gameMode: ItemLocation('core', 'klondike'),
      ),
      toolbar: const GameToolbar(
        editable: false,
        boardHints: BoardHints(
          stacks: StackedCellMergeStrategy(
            firstRow: 1,
            lastRow: 19,
            visiblePercentage: 46,
          ),
          names: ['move'],
          markers: [0, 1, 0],
          moves: [
            [1, 2, 0, 0, 1, 0],
            [1, 0, 0, 3, 0, 0],
          ],
        ),
      ),
    );
    final (bloc, game, _) = await _renderBoard(tester, world, assets);
    expect(game.bloc.state.table.background, ItemLocation('core', 'grid'));
    GameCell cell(int x, int y) => game.grid.children
        .whereType<GameCell>()
        .singleWhere((c) => c.toDefinition() == VectorDefinition(x, y));
    Offset point(GameCell c, {double x = 64, double y = 64}) =>
        game.camera.localToGlobal(c.position + Vector2(x, y)).toOffset();

    final back = cell(1, 1), upper = cell(1, 2), lower = cell(1, 3);
    final step = lower.y - upper.y;
    expect(back.y, greaterThanOrEqualTo(128));
    expect(upper.y - back.y, inExclusiveRange(0, step));
    expect(step, lessThan(lower.height));
    expect(upper.isCovered, isTrue);
    expect(lower.isCovered, isFalse);
    expect(lower.height, 128);
    final run = point(upper, y: step / 2);
    final fan = cell(1, 0);
    final sprites = fan.children.whereType<SpriteComponent>();
    expect(sprites, hasLength(3));
    expect(sprites.map((s) => s.x).toSet(), hasLength(3));
    final front = point(fan);
    expect(fan.x, 256);

    await tester.tapAt(run);
    await tester.tapAt(point(lower, y: 100));
    await tester.tapAt(front);
    expect(bloc.inputs.whereType<CellSwitched>().map((e) => e.cell), [
      king,
      const VectorDefinition(1, 3),
      waste,
    ]);

    final originals = game.grid
        .descendants()
        .whereType<SpriteComponent>()
        .toSet();
    List<SpriteComponent> moving() => game.grid
        .descendants()
        .whereType<SpriteComponent>()
        .where((sprite) => !originals.contains(sprite))
        .toList();
    final draw = await tester.startGesture(front);
    await draw.moveTo(point(cell(3, 0)));
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.dragging, (waste, 0));
    expect(moving().single.sprite, same(sprites.last.sprite));
    await draw.up();
    await tester.pump(const Duration(milliseconds: 16));

    final drag = await tester.startGesture(run);
    await drag.moveTo(point(cell(0, 1)));
    await tester.pump(const Duration(milliseconds: 16));
    expect(game.dragging, (king, 0));
    final ghosts = moving();
    expect(ghosts, hasLength(2));
    expect(ghosts[1].y - ghosts[0].y, closeTo(step, 0.001));
    expect(game.targetMarker(empty), 'move');
    await drag.up();
    await tester.pump(kDoubleTapMinTime);
    expect(moving(), isEmpty);
    expect(bloc.inputs.whereType<ObjectsMoved>(), [
      ObjectsMoved('', [0], waste, const VectorDefinition(3, 0)),
      ObjectsMoved('', [0], king, empty),
    ]);

    // Nothing changes until the server actually moves the two cards and
    // exposes the old back. Input still uses the final logical coordinates.
    final oldBack = back.children.whereType<SpriteComponent>().single.sprite;
    final updated = {...table.cells}
      ..remove(king)
      ..remove(const VectorDefinition(1, 3))
      ..[empty] = pile('spade-king')
      ..[const VectorDefinition(0, 2)] = pile('heart-queen')
      ..[const VectorDefinition(1, 1)] = pile('club-ace');
    bloc.project(world.copyWith.table.cellsBox(content: updated));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 8)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    final revealed = back.children.whereType<SpriteComponent>().single;
    final landed = cell(0, 1).children.whereType<SpriteComponent>().single;
    expect(revealed.sprite, same(oldBack));
    expect(revealed.scale.x, inExclusiveRange(0, 1));
    expect(landed.y, greaterThan(64));
    await tester.pump(const Duration(milliseconds: 300));
    expect(revealed.sprite, isNot(same(oldBack)));
    expect(revealed.scale.x, closeTo(1, 0.001));
    expect(landed.y, closeTo(64, 0.001));
    expect(cell(0, 2).y - cell(0, 1).y, closeTo(step, 0.001));

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    expect(game.grid.animateCards, isFalse);
    bloc.project(
      world.copyWith.table.cellsBox(
        content: {...updated, waste: updated[waste]!.copyWith(quarterTurns: 1)},
      ),
    );
    await _frames(tester);
    expect(fan.x, 256);
    expect(sprites, hasLength(3));
    expect(sprites.map((s) => s.y).toSet(), hasLength(3));
    for (final sprite in sprites) {
      expect(sprite.angle, closeTo(pi / 2, 0.001));
      expect(sprite.x, 64);
      expect(sprite.y - sprite.width / 2, greaterThanOrEqualTo(-0.001));
      expect(sprite.y + sprite.width / 2, lessThanOrEqualTo(128.001));
    }
    // Draw-three cards must fan down the stock column, leaving the
    // foundation below and the right-to-left tableau beside it accessible.
    bloc.project(
      _withStackEdge(
        world.copyWith.table.cellsBox(content: updated),
        FigureEdge.right,
      ),
    );
    await _frames(tester);
    final sidewaysFan = cell(1, 0);
    final sidewaysCards = sidewaysFan.children.whereType<SpriteComponent>();
    expect(sidewaysFan.x, cell(0, 0).x);
    expect(sidewaysFan.y, 256);
    expect(sidewaysCards.map((s) => s.x), [64, 64, 64]);
    expect(sidewaysCards.map((s) => s.y), [-64, 0, 64]);
    expect(cell(3, 0).y, sidewaysFan.y + sidewaysFan.height);
    expect(cell(0, 1).x - cell(0, 2).x, closeTo(step, 0.001));
    bloc.inputs.clear();
    await tester.tapAt(point(sidewaysFan));
    await tester.pump(kDoubleTapMinTime);
    expect(bloc.inputs.whereType<CellSwitched>().single.cell, waste);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
