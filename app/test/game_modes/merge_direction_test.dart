import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/helpers/asset.dart';
import 'package:setonix/pages/game/merge.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix/widgets/stack_direction.dart';
import 'package:setonix_api/setonix_api.dart';

class _Assets extends Fake implements GameAssetManager {}

class _Multiplayer extends Fake implements MultiplayerCubit {}

class _World extends Fake implements WorldBloc {
  final changes = <CellMergeStrategyChanged>[];

  @override
  final ClientWorldState state;

  _World(GameTable table)
    : state = ClientWorldState(
        world: WorldState(
          data: SetonixData.empty(),
          table: table,
          tableName: 'table',
        ),
        colorScheme: ThemeData().colorScheme,
        assetManager: _Assets(),
        multiplayer: _Multiplayer(),
      );

  @override
  Future<void> process(WorldEvent event) async {
    changes.add(event as CellMergeStrategyChanged);
  }
}

void main() {
  final cell = GlobalVectorDefinition('table', 3, 5);

  Future<_World> edit(
    WidgetTester tester,
    LayoutCellMergeStrategy strategy, {
    GameTable table = const GameTable(),
  }) async {
    final world = _World(table);
    await tester.pumpWidget(
      RepositoryProvider<WorldBloc>.value(
        value: world,
        child: MaterialApp(
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            LeapLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => MergeDialog(
                    cell: cell,
                    initialStrategy: strategy,
                    initialSpan: 4,
                  ),
                ),
                child: const Text('Edit'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    return world;
  }

  const directions = [
    (FigureEdge.top, 'Top'),
    (FigureEdge.right, 'Right'),
    (FigureEdge.bottom, 'Bottom'),
    (FigureEdge.left, 'Left'),
  ];
  for (final (index, current) in directions.indexed) {
    final (from, fromLabel) = current;
    final (to, toLabel) = directions[(index + 1) % directions.length];
    testWidgets('a phone can edit a stack from $fromLabel to $toLabel', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = await edit(
        tester,
        StackedCellMergeStrategy(startEdge: from, visiblePercentage: 37),
      );
      final picker = find.byType(StackDirectionPicker);
      expect(tester.widget<StackDirectionPicker>(picker).value, from);
      expect(find.text('Stack from'), findsOneWidget);
      expect(find.text('Visible percentage'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNWidgets(4));
      expect(find.text('Reverse'), findsNothing);
      expect(find.byType(SegmentedButton<CellMergeDirection>), findsNothing);

      await tester.ensureVisible(find.text(toLabel));
      await tester.tap(find.text(toLabel));
      await tester.pumpAndSettle();
      expect(tester.widget<StackDirectionPicker>(picker).value, to);
      expect(world.changes, isEmpty);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final change = world.changes.single;
      expect(change.cell, cell);
      expect(change.span, 4);
      final stack = change.strategy as StackedCellMergeStrategy;
      expect(stack.startEdge, to);
      expect(stack.visiblePercentage, 37);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a stack can grow inward at the right edge of a table', (
    tester,
  ) async {
    final world = await edit(
      tester,
      const StackedCellMergeStrategy(startEdge: FigureEdge.left),
      table: const GameTable(
        minCell: VectorDefinition.zero,
        maxCell: VectorDefinition(3, 5),
      ),
    );
    final save = find.widgetWithText(ElevatedButton, 'Save');
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    expect(find.textContaining('table edge'), findsOneWidget);
    await tester.tap(find.text('Right'));
    await tester.pumpAndSettle();
    expect(find.textContaining('table edge'), findsNothing);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      world.changes.single.strategy,
      const StackedCellMergeStrategy(startEdge: FigureEdge.right),
    );
  });

  testWidgets('Distribute keeps independent axis and reverse controls', (
    tester,
  ) async {
    final world = await edit(
      tester,
      const DistributeCellMergeStrategy(maxCards: 7, fillVariableSpace: true),
    );
    expect(find.byType(StackDirectionPicker), findsNothing);
    for (final label in ['Reverse', 'Vertical']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final result = world.changes.single.strategy as DistributeCellMergeStrategy;
    expect(result.direction, CellMergeDirection.vertical);
    expect(result.reverse, isTrue);
    expect(result.maxCards, 7);
    expect(result.fillVariableSpace, isTrue);
    expect(tester.takeException(), isNull);
  });
}
