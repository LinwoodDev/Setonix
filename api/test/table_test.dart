import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

void main() {
  const table = GameTable(
    minCell: VectorDefinition(-1, 0),
    maxCell: VectorDefinition(1, 2),
  );

  test('private cards stay on their table and out of saves and snapshots', () {
    final face = GameObject(ItemLocation('core', 'cards'), variation: 'club-3');
    final personal = table.copyWith.cellsBox(
      content: {
        VectorDefinition.zero: TableCell(objects: [face]),
      },
    );
    final hints = BoardHints(
      view: personal,
      stacks: const StackedCellMergeStrategy(firstRow: 1, lastRow: 2),
    );
    final received = BoardHintsMapper.fromJson(hints.toJson());
    final state = WorldState(
      table: table,
      data: SetonixData.empty(),
      toolbar: GameToolbar(boardHints: received),
    );
    expect(received.stacks, hints.stacks);
    expect(state.visibleTable.getCell(VectorDefinition.zero).objects, [face]);
    expect(state.copyWith(tableName: 'other').visibleTable, same(table));
    expect(
      state.copyWith(toolbar: const GameToolbar()).visibleTable,
      same(table),
    );
    expect(state.protectTable(2).cells, isEmpty);
    expect(state.save().getTable()!.cells, isEmpty);
  });

  test('restricts cells to the configured inclusive range', () {
    expect(table.isRestricted, isTrue);
    expect(table.containsCell(const VectorDefinition(-1, 0)), isTrue);
    expect(table.containsCell(const VectorDefinition(1, 2)), isTrue);
    expect(table.containsCell(const VectorDefinition(-2, 0)), isFalse);
    expect(table.containsCell(const VectorDefinition(0, 3)), isFalse);
  });

  test('does not allow merges beyond a table boundary', () {
    const start = VectorDefinition(0, 1);
    const layout = DistributeCellMergeStrategy();
    expect(table.canMerge(start, layout, 2), isTrue);
    expect(table.canMerge(start, layout, 3), isFalse);
  });

  test('saved cells retain their polymorphic layout', () {
    const strategy = DistributeCellMergeStrategy(maxCards: 52);
    final cell = TableCell(merge: strategy);
    final decoded = TableCellMapper.fromJson(cell.toJson());
    expect(decoded.merge, strategy);
  });

  test('serializes table bounds', () {
    final decoded = GameTableMapper.fromJson(table.toJson());

    expect(decoded.minCell, const VectorDefinition(-1, 0));
    expect(decoded.maxCell, const VectorDefinition(1, 2));
  });

  test('updates table bounds through a world event', () {
    final state = WorldState(data: SetonixData.empty());

    final updated = processServerEvent(
      TableBoundsChanged(
        '',
        minCell: const VectorDefinition(0, 0),
        maxCell: const VectorDefinition(2, 2),
      ),
      state,
      signature: const [],
    ).state!;

    expect(updated.table.minCell, const VectorDefinition(0, 0));
    expect(updated.table.maxCell, const VectorDefinition(2, 2));
  });
}
