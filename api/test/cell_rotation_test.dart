import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

final class _Assets extends AssetManager {
  @override
  Iterable<MapEntry<String, SetonixData>> get packs => const [];

  @override
  SetonixData? getPack(String key) => null;

  @override
  bool hasPack(String key) => false;
}

WorldState _apply(WorldState state, ServerWorldEvent event) =>
    processServerEvent(event, state, signature: const []).state!;

void main() {
  final cell = GlobalVectorDefinition('', 0, 0);
  final asset = ItemLocation('core', 'cards');
  final card = GameObject(asset, variation: 'heart-ace');
  final assets = _Assets();
  final initial = WorldState(data: SetonixData.empty());

  test('legacy cells and rotation messages have separate defaults', () {
    expect(TableCellMapper.fromJson('{}').quarterTurns, 0);
    final event = WorldEventMapper.fromJson(
      '{"type":"CellRotated","cell":{"table":"","x":0,"y":0}}',
    );
    expect(event, CellRotated(cell, quarterTurns: 1));
    final reverse = CellRotated(cell, quarterTurns: -1);
    final wire = encodeNetworkEvent(reverse);
    expect(WorldEventMapper.fromJson(wire), reverse);
    expect(HybridWorldEventMapper.fromJson(wire), reverse);
    expect(reverse, isA<ClientWorldEvent>());
    expect(reverse, isA<ServerWorldEvent>());
  });

  test('absolute angles stay in range and fractional turns are rejected', () {
    for (final invalid in [-1, 4]) {
      expect(() => TableCell(quarterTurns: invalid), throwsRangeError);
      expect(
        () => TableCellMapper.fromMap({'quarterTurns': invalid}),
        throwsA(isA<Exception>()),
      );
    }
    expect(
      () => TableCellMapper.fromJson('{"quarterTurns":1.5}'),
      throwsA(isA<Exception>()),
    );
    expect(
      () => WorldEventMapper.fromMap({
        ...CellRotated(cell).toMap(),
        'quarterTurns': 0.5,
      }),
      throwsA(isA<Exception>()),
    );
  });

  test('an empty rotated position survives a save until its fourth turn', () {
    var state = initial;
    for (var turn = 1; turn <= 4; turn++) {
      state = _apply(state, CellRotated(cell));
      final saved = state.save().getTable()!;
      expect(saved.getCell(cell.position).quarterTurns, turn % 4);
      expect(saved.cells.containsKey(cell.position), turn < 4);
      state = state.copyWith(table: saved);
    }
    expect(initial.table.cells, isEmpty);
    expect(state.table.cells, isEmpty);
  });

  test('signed turns compose without touching the rest of the cell', () {
    final original = TableCell(
      objects: [card],
      tiles: [BoardTile(ItemLocation('core', 'board'), VectorDefinition.zero)],
      merge: const StackedCellMergeStrategy(),
    );
    var state = initial.copyWith.table.cellsBox(
      content: {cell.position: original},
    );
    for (final (amount, expected) in [
      (-1, 3),
      (2, 1),
      (-6, 3),
      (5, 0),
      (4, 0),
    ]) {
      state = _apply(state, CellRotated(cell, quarterTurns: amount));
      expect(
        state.table.getCell(cell.position),
        original.copyWith(quarterTurns: expected),
      );
    }
  });

  test('moving the last card preserves both positions independently', () {
    final target = GlobalVectorDefinition('', 1, 0);
    var state = _apply(initial, CellRotated(cell));
    state = _apply(state, CellRotated(target, quarterTurns: 2));
    state = _apply(state, ObjectsChanged(cell, [card]));
    state = _apply(
      state,
      ObjectsMoved('', [0], cell.position, target.position),
    );
    expect(state.table.getCell(cell.position), TableCell(quarterTurns: 1));
    expect(
      state.table.getCell(target.position),
      TableCell(objects: [card], quarterTurns: 2),
    );
  });

  test(
    'targeted deletion shortens a rotated pile without changing its angle',
    () {
      final other = GameObject(asset, variation: 'spade-2');
      final start = _apply(initial, ObjectsChanged(cell, [card, other, card]));
      var state = _apply(start, CellRotated(cell));
      for (final indices in [
        [-1],
        [3],
        [0, 0],
      ]) {
        final event = ObjectsRemoved(cell, objects: indices);
        expect(
          isValidClientEvent(event, 2, state, assetManager: assets),
          isFalse,
        );
        expect(isValidServerEvent(event, state), isFalse);
      }
      state = _apply(state, ObjectsRemoved(cell, objects: [0, 2]));
      expect(
        state.table.getCell(cell.position),
        TableCell(objects: [other], quarterTurns: 1),
      );
      expect(start.table.getCell(cell.position).objects, [card, other, card]);
      state = _apply(state, ObjectsRemoved.single(cell, object: 0));
      expect(state.table.getCell(cell.position), TableCell(quarterTurns: 1));
    },
  );

  test('rotation respects the named table and rejects missing or out-of-bounds cells', () {
    const table = GameTable(
      minCell: VectorDefinition.zero,
      maxCell: VectorDefinition.one,
    );
    final state = initial.updateTable('side', table);
    for (final invalid in [
      GlobalVectorDefinition('missing', 0, 0),
      GlobalVectorDefinition('side', -1, 0),
      GlobalVectorDefinition('side', 1, 2),
    ]) {
      final event = CellRotated(invalid);
      expect(
        isValidClientEvent(event, 2, state, assetManager: assets),
        isFalse,
      );
      expect(
        processServerEvent(event, state, signature: const []).state,
        isNull,
      );
    }
    final corner = CellRotated(GlobalVectorDefinition('side', 1, 1));
    expect(isValidClientEvent(corner, 2, state, assetManager: assets), isTrue);
    final rotated = _apply(state, corner);
    expect(rotated.table.cells, isEmpty);
    expect(
      rotated.getTable('side')!.getCell(VectorDefinition.one).quarterTurns,
      1,
    );
  });

  test(
    'only authorized players rotate claimed cells and no face is broadcast',
    () async {
      final hidden = card.copyWith(hidden: true);
      final state = _apply(initial, ObjectsChanged(cell, [hidden])).copyWith(
        info: GameInfo(
          teams: {
            'red': GameTeam(claimedCells: {cell}),
          },
        ),
        teamMembers: {
          'red': {2},
        },
      );
      final event = CellRotated(cell);
      expect(
        await processClientEvent(event, 3, state, assetManager: assets),
        isNull,
      );
      final reply = await processClientEvent(
        event,
        2,
        state,
        assetManager: assets,
      ) as UpdateServerResponse;
      expect(reply.main!.data, event);
      expect(reply.needsUpdate, isEmpty);
      final rotated = _apply(state, event);
      final snapshot = WorldEventMapper.fromJson(
        encodeNetworkEvent(WorldInitialized(table: rotated.table)),
      ) as WorldInitialized;
      for (final table in [rotated.protectTable(3), snapshot.table!]) {
        final received = table.getCell(cell.position);
        expect(received.quarterTurns, 1);
        expect(received.objects.single.variation, isNull);
      }
      expect(rotated.save().getTable()!.getCell(cell.position).objects, [
        hidden,
      ]);
      final hints = BoardHints(view: rotated.table);
      final view = BoardHintsMapper.fromJson(hints.toJson()).view!;
      expect(view.getCell(cell.position).quarterTurns, 1);
    },
  );
}
