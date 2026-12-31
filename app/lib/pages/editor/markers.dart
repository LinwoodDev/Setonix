import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/editor.dart';
import 'package:setonix/board/marker.dart';
import 'package:setonix/pages/editor/textures.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

String _label(AppLocalizations loc, MarkerType type) => switch (type) {
  MarkerType.dot => loc.markerDot,
  MarkerType.ring => loc.markerRing,
  MarkerType.corners => loc.markerCorners,
  MarkerType.border => loc.markerBorder,
  MarkerType.fill => loc.markerFill,
  MarkerType.texture => loc.texture,
};

class ModeMarkersEditor extends StatelessWidget {
  final Map<String, List<MarkerLayer>> markers;
  final ValueChanged<Map<String, List<MarkerLayer>>> onChanged;

  const ModeMarkersEditor({
    super.key,
    required this.markers,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final styles = {...BoardMarkers.defaultStyles, ...markers};

    Future<void> edit(String id, [int? index]) async {
      final layers = [...?styles[id]];
      if (index == null) {
        layers.add(const MarkerLayer(type: MarkerType.dot, scale: 0.3));
      }
      final current = index ?? layers.length - 1;
      final cubit = context.read<EditorCubit>();
      final result = await showDialog<MarkerLayer>(
        context: context,
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: _LayerDialog(id, layers, current),
        ),
      );
      if (result == null || !context.mounted) return;
      layers[current] = result;
      onChanged({...markers, id: layers});
    }

    Widget marker(String id, List<MarkerLayer> layers) {
      final preset = BoardMarkers.defaultStyles.containsKey(id);
      return ExpansionTile(
        key: PageStorageKey(id),
        leading: _preview(context, layers),
        title: Text(id),
        subtitle: Text(layers.map((l) => _label(loc, l.type)).join(' + ')),
        children: [
          for (final (index, layer) in layers.indexed)
            ListTile(
              leading: _preview(context, [layer]),
              title: Text(_label(loc, layer.type)),
              onTap: () => edit(id, index),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (index > 0)
                    IconButton(
                      tooltip: loc.moveLayerUp,
                      icon: const Icon(PhosphorIconsLight.arrowUp),
                      onPressed: () {
                        final next = [...layers]..removeAt(index);
                        next.insert(index - 1, layer);
                        onChanged({...markers, id: next});
                      },
                    ),
                  if (layers.length > 1)
                    IconButton(
                      tooltip: loc.remove,
                      icon: const Icon(PhosphorIconsLight.trash),
                      onPressed: () => onChanged({
                        ...markers,
                        id: [...layers]..removeAt(index),
                      }),
                    ),
                ],
              ),
            ),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: () => edit(id),
                icon: const Icon(PhosphorIconsLight.plus),
                label: Text(loc.addLayer),
              ),
              if (markers.containsKey(id))
                TextButton(
                  onPressed: () => onChanged({...markers}..remove(id)),
                  child: Text(preset ? loc.reset : loc.delete),
                ),
            ],
          ),
        ],
      );
    }

    return ListView(
      children: [
        Text(loc.markerHelp, style: Theme.of(context).textTheme.bodySmall),
        TextButton.icon(
          icon: const Icon(PhosphorIconsLight.plus),
          label: Text(loc.addMarker),
          onPressed: () async {
            final validate = defaultNameValidator(
              context,
              styles.keys.toList(),
            );
            final id = await showDialog<String>(
              context: context,
              builder: (_) => NameDialog(
                title: loc.addMarker,
                validator: (_) =>
                    (name) => validate(null)(name?.trim()),
              ),
            );
            if (id != null && context.mounted) await edit(id.trim());
          },
        ),
        for (final entry in styles.entries) marker(entry.key, entry.value),
      ],
    );
  }
}

class _LayerDialog extends StatefulWidget {
  final String id;
  final List<MarkerLayer> layers;
  final int index;

  const _LayerDialog(this.id, this.layers, this.index);

  @override
  State<_LayerDialog> createState() => _LayerDialogState();
}

class _LayerDialogState extends State<_LayerDialog> {
  late MarkerLayer layer = widget.layers[widget.index];

  void update(MarkerLayer value) => setState(() => layer = value);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final color = SRGBColor.tryParse(layer.color ?? '#008C84');
    final texture = layer.type == MarkerType.texture;
    final layers = [...widget.layers]..[widget.index] = layer;
    Widget choice<T>(
      String label,
      T current,
      Map<T, String> values,
      ValueChanged<T?> onSelected,
    ) => DropdownMenu<T>(
      expandedInsets: EdgeInsets.zero,
      label: Text(label),
      initialSelection: current,
      onSelected: onSelected,
      dropdownMenuEntries: [
        for (final entry in values.entries)
          DropdownMenuEntry(value: entry.key, label: entry.value),
      ],
    );

    return ResponsiveAlertDialog(
      title: Row(
        children: [
          _preview(context, layers, size: 56),
          const SizedBox(width: 12),
          Expanded(child: Text(widget.id, overflow: TextOverflow.ellipsis)),
        ],
      ),
      constraints: const BoxConstraints(maxWidth: LeapBreakpoints.compact),
      content: ListView(
        shrinkWrap: true,
        children: [
          choice(loc.markerShape, layer.type, {
            for (final type in MarkerType.values) type: _label(loc, type),
          }, (type) => update(layer.copyWith(type: type ?? layer.type))),
          if (texture)
            EditorTextureListTile(
              value: layer.texture ?? '',
              onChanged: (value) => update(layer.copyWith(texture: value)),
            ),
          ListTile(
            title: Text(loc.color),
            subtitle: Text(layer.color ?? loc.automatic),
            trailing: layer.color == null
                ? null
                : IconButton(
                    tooltip: loc.reset,
                    icon: const Icon(PhosphorIconsLight.clockCounterClockwise),
                    onPressed: () => update(layer.copyWith(color: null)),
                  ),
            onTap: () async {
              final result = await showDialog<ColorPickerResponse>(
                context: context,
                builder: (_) => ColorPicker(value: color),
              );
              if (result != null && mounted) {
                update(
                  layer.copyWith(
                    color: result.toSRGB().toHexString(alpha: false),
                  ),
                );
              }
            },
          ),
          ExactSlider(
            label: '${loc.size} (%)',
            value: layer.scale * 100,
            min: 5,
            clampValue: true,
            fractionDigits: 0,
            onChanged: (value) => update(layer.copyWith(scale: value / 100)),
          ),
          ExactSlider(
            label: '${loc.opacity} (%)',
            value: layer.opacity * 100,
            clampValue: true,
            fractionDigits: 0,
            onChanged: (value) => update(layer.copyWith(opacity: value / 100)),
          ),
          const SizedBox(height: 8),
          choice<String?>(loc.position, layer.alignment, {
            null: loc.center,
            'topLeft': loc.topLeft,
            'topRight': loc.topRight,
            'bottomLeft': loc.bottomLeft,
            'bottomRight': loc.bottomRight,
          }, (value) => update(layer.copyWith(alignment: value))),
          const SizedBox(height: 12),
          choice<bool?>(loc.markerOrder, layer.foreground, {
            null: loc.automatic,
            false: loc.behindPieces,
            true: loc.abovePieces,
          }, (value) => update(layer.copyWith(foreground: value))),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.cancel),
        ),
        ElevatedButton(
          onPressed: texture && (layer.texture?.isEmpty ?? true)
              ? null
              : () => Navigator.pop(context, layer),
          child: Text(loc.save),
        ),
      ],
    );
  }
}

Widget _preview(
  BuildContext context,
  List<MarkerLayer> layers, {
  double size = 36,
}) {
  Widget previewLayer(MarkerLayer layer) {
    if (layer.type == MarkerType.texture && layer.texture != null) {
      final bytes = context.read<EditorCubit>().state.getTexture(
        layer.texture!,
      );
      if (bytes != null) {
        final scale = layer.scale.clamp(0.0, 1.0);
        return FractionallySizedBox(
          widthFactor: scale,
          heightFactor: scale,
          alignment: BoardMarkers.alignmentFor(layer),
          child: Image.memory(
            bytes,
            fit: BoxFit.fill,
            opacity: AlwaysStoppedAnimation(layer.opacity.clamp(0.0, 1.0)),
            color: SRGBColor.tryParse(layer.color ?? '')?.toColor(),
            colorBlendMode: BlendMode.srcIn,
          ),
        );
      }
    }
    return CustomPaint(painter: _LayerPainter(layer));
  }

  return SizedBox.square(
    dimension: size,
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (final foreground in [false, true])
          for (final layer in layers)
            if (BoardMarkers.isForeground(layer) == foreground)
              previewLayer(layer),
      ],
    ),
  );
}

class _LayerPainter extends CustomPainter {
  final MarkerLayer layer;
  const _LayerPainter(this.layer);

  @override
  void paint(Canvas canvas, Size size) =>
      BoardMarkers.paintLayer(canvas, size, layer);

  @override
  bool shouldRepaint(_LayerPainter oldDelegate) => oldDelegate.layer != layer;
}
