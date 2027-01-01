import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix_api/setonix_api.dart'
    show CellRotated, GlobalVectorDefinition;

class GameFilterView extends StatefulWidget {
  const GameFilterView({super.key});

  @override
  State<GameFilterView> createState() => _GameFilterViewState();
}

class _GameFilterViewState extends State<GameFilterView> {
  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WorldBloc, ClientWorldState>(
      buildWhen: (previous, current) =>
          previous.showHand != current.showHand ||
          previous.selectedCell != current.selectedCell ||
          previous.world.toolbar != current.world.toolbar ||
          (current.selectedCell != null && previous.table != current.table) ||
          previous.showDuplicates != current.showDuplicates,
      builder: (context, state) {
        final toolbar = state.world.toolbar;
        if (!state.showHand || !toolbar.editable) {
          return const SizedBox.shrink();
        }
        final selected = state.selectedCell;
        if (selected != null) {
          final cell = state.toGlobal(state.getLocalParentCell(selected));
          if (!state.isCellVisible(cell) ||
              toolbar.actions.any((action) => action.showInToolbar)) {
            return const SizedBox.shrink();
          }
          return _CellRotationBar(
            cell: cell,
            turns: state.table.getCell(cell.position).quarterTurns,
          );
        }
        return SafeArea(
          minimum: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                elevation: 3,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      Expanded(
                        child: SearchBar(
                          leading: const Icon(
                            PhosphorIconsLight.magnifyingGlass,
                          ),
                          hintText: AppLocalizations.of(context).search,
                          onChanged: (value) => context.read<WorldBloc>().add(
                            SearchTermChanged(value),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(PhosphorIconsLight.stack),
                        selectedIcon: const Icon(PhosphorIconsFill.stack),
                        tooltip: AppLocalizations.of(context).showDuplicates,
                        isSelected: state.showDuplicates,
                        onPressed: () => context.read<WorldBloc>().add(
                          ShowDuplicatesChanged.toggle(),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(PhosphorIconsLight.x),
                        tooltip: AppLocalizations.of(context).close,
                        onPressed: () => context.read<WorldBloc>().process(
                          HandChanged.toggle(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CellRotationBar extends StatelessWidget {
  final GlobalVectorDefinition cell;
  final int turns;

  const _CellRotationBar({required this.cell, required this.turns});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    void rotate(int amount) => context.read<WorldBloc>().process(
      CellRotated(cell, quarterTurns: amount),
    );

    return SafeArea(
      minimum: const EdgeInsets.all(8),
      child: Align(
        alignment: Alignment.topCenter,
        child: Card(
          elevation: 3,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: loc.rotateCellLeft,
                icon: const Icon(PhosphorIconsLight.arrowCounterClockwise),
                onPressed: () => rotate(-1),
              ),
              SizedBox(
                width: 52,
                child: Text('${turns * 90}°', textAlign: TextAlign.center),
              ),
              IconButton(
                tooltip: loc.rotateCellRight,
                icon: const Icon(PhosphorIconsLight.arrowClockwise),
                onPressed: () => rotate(1),
              ),
              const SizedBox(height: 24, child: VerticalDivider()),
              Tooltip(
                message: loc.rotateCellHalfTurn,
                child: TextButton(
                  onPressed: () => rotate(2),
                  child: const Text('180°'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
