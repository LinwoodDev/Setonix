import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix/widgets/stack_direction.dart';
import 'package:setonix_api/setonix_api.dart';

class MergeDialog extends StatefulWidget {
  final GlobalVectorDefinition cell;
  final LayoutCellMergeStrategy? initialStrategy;
  final int initialSpan;

  const MergeDialog({
    super.key,
    required this.cell,
    this.initialStrategy,
    this.initialSpan = 1,
  });

  @override
  State<MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<MergeDialog> {
  late LayoutCellMergeStrategy? _strategy = widget.initialStrategy;
  late int _span = widget.initialSpan;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final bloc = context.read<WorldBloc>();
    final change = CellMergeStrategyChanged(
      widget.cell,
      _strategy,
      span: _span,
    );
    final fits = context.select<WorldBloc, bool>(
      (bloc) => change.isValidFor(bloc.state.world),
    );

    return ResponsiveAlertDialog(
      title: Text(loc.mergeStrategy),
      constraints: const BoxConstraints(maxWidth: LeapBreakpoints.compact),
      content: ListView(
        shrinkWrap: true,
        children: [
          DropdownMenu<String?>(
            expandedInsets: EdgeInsets.zero,
            label: Text(loc.merge),
            initialSelection: switch (_strategy) {
              StackedCellMergeStrategy() => 'stacked',
              DistributeCellMergeStrategy() => 'distribute',
              _ => null,
            },
            onSelected: (value) {
              setState(() {
                if (value == 'stacked') {
                  _strategy = const StackedCellMergeStrategy();
                } else if (value == 'distribute') {
                  _strategy = const DistributeCellMergeStrategy();
                } else {
                  _strategy = null;
                }
              });
            },
            dropdownMenuEntries: [
              DropdownMenuEntry(value: null, label: loc.none),
              DropdownMenuEntry(value: 'stacked', label: loc.stacked),
              DropdownMenuEntry(value: 'distribute', label: loc.distribute),
            ],
          ),
          if (_strategy != null) ...[
            const SizedBox(height: 16),
            ExactSlider(
              header: Text(loc.span),
              contentPadding: EdgeInsets.zero,
              value: _span.toDouble(),
              min: 1,
              max: 10,
              divide: true,
              fractionDigits: 0,
              onChanged: (value) {
                setState(() {
                  _span = value.toInt();
                });
              },
            ),
          ],
          if (_strategy case final StackedCellMergeStrategy stack) ...[
            const SizedBox(height: 16),
            StackDirectionPicker(
              value: stack.startEdge,
              onChanged: (edge) => setState(() {
                _strategy = stack.copyWith(startEdge: edge);
              }),
            ),
            const SizedBox(height: 16),
            ExactSlider(
              header: Text(loc.visiblePercentage),
              contentPadding: EdgeInsets.zero,
              label: '%',
              value: stack.visiblePercentage.toDouble(),
              min: 0,
              max: 100,
              fractionDigits: 0,
              sliderStep: 1,
              onChanged: (value) {
                setState(() {
                  _strategy = stack.copyWith(visiblePercentage: value.toInt());
                });
              },
            ),
          ],
          if (_strategy case final DistributeCellMergeStrategy distribute) ...[
            const SizedBox(height: 16),
            ExactSlider(
              header: Text(loc.maxCards),
              contentPadding: EdgeInsets.zero,
              value: distribute.maxCards.toDouble(),
              min: 1,
              max: 20,
              divide: true,
              fractionDigits: 0,
              onChanged: (value) {
                setState(() {
                  _strategy = distribute.copyWith(maxCards: value.toInt());
                });
              },
            ),
            SwitchListTile(
              title: Text(loc.fillVariableSpace),
              value: distribute.fillVariableSpace,
              onChanged: (value) {
                setState(() {
                  _strategy = distribute.copyWith(fillVariableSpace: value);
                });
              },
            ),
            SwitchListTile(
              title: Text(loc.reverse),
              value: distribute.reverse,
              onChanged: (value) {
                setState(() {
                  _strategy = distribute.copyWith(reverse: value);
                });
              },
            ),
            const SizedBox(height: 8),
            SegmentedButton<CellMergeDirection>(
              segments: [
                ButtonSegment(
                  value: CellMergeDirection.horizontal,
                  label: Text(loc.horizontal),
                ),
                ButtonSegment(
                  value: CellMergeDirection.vertical,
                  label: Text(loc.vertical),
                ),
              ],
              selected: {distribute.direction},
              onSelectionChanged: (value) {
                setState(() {
                  _strategy = distribute.copyWith(direction: value.first);
                });
              },
            ),
          ],
          if (!fits)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                loc.mergeDoesNotFit,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(loc.cancel),
        ),
        ElevatedButton(
          onPressed: fits
              ? () {
                  bloc.process(change);
                  Navigator.of(context).pop();
                }
              : null,
          child: Text(loc.save),
        ),
      ],
    );
  }
}
