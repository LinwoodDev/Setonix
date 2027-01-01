import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

String _stackDirectionLabel(AppLocalizations loc, FigureEdge edge) =>
    switch (edge) {
      FigureEdge.top => loc.stackFromTop,
      FigureEdge.right => loc.stackFromRight,
      FigureEdge.bottom => loc.stackFromBottom,
      FigureEdge.left => loc.stackFromLeft,
    };

/// Chooses the physical edge where the first card in the stack sits.
class StackDirectionPicker extends StatelessWidget {
  final FigureEdge value;
  final ValueChanged<FigureEdge> onChanged;

  const StackDirectionPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    Widget option(FigureEdge edge, IconData icon) => ChoiceChip(
      avatar: Icon(value == edge ? PhosphorIconsBold.check : icon, size: 18),
      label: Text(_stackDirectionLabel(loc, edge)),
      showCheckmark: false,
      selected: value == edge,
      onSelected: (_) => onChanged(edge),
    );

    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(loc.stackFrom, style: TextTheme.of(context).titleSmall),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              option(FigureEdge.top, PhosphorIconsLight.alignTop),
              option(FigureEdge.right, PhosphorIconsLight.alignRight),
              option(FigureEdge.bottom, PhosphorIconsLight.alignBottom),
              option(FigureEdge.left, PhosphorIconsLight.alignLeft),
            ],
          ),
        ],
      ),
    );
  }
}
