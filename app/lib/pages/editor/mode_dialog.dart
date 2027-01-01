import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/editor.dart';
import 'package:setonix/pages/editor/markers.dart';
import 'package:setonix_api/setonix_api.dart';

class ModeEditorDialog extends StatefulWidget {
  final String name;

  const ModeEditorDialog({super.key, required this.name});

  @override
  State<ModeEditorDialog> createState() => _ModeEditorDialogState();
}

class _ModeEditorDialogState extends State<ModeEditorDialog> {
  late GameMode _value;
  // Keep the draft outside the tab so incomplete input survives a tab change.
  late String _minimum, _maximum, _recommended;

  @override
  void initState() {
    super.initState();
    final editorState = context.read<EditorCubit>().state;
    _value = editorState.getMode(widget.name) ?? GameMode();
    final players = _value.players;
    _minimum = players?.min.toString() ?? '';
    _maximum = players?.max?.toString() ?? '';
    _recommended = players?.recommended?.toString() ?? '';
  }

  Widget _playerField(
    String label,
    String initial,
    ValueChanged<String> update, {
    bool last = false,
  }) => TextFormField(
    initialValue: initial,
    decoration: InputDecoration(labelText: label, filled: true),
    keyboardType: TextInputType.number,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onChanged: (text) => setState(() => update(text)),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final value = _value;
    final empty = _minimum.isEmpty && _maximum.isEmpty && _recommended.isEmpty;
    final min = int.tryParse(_minimum, radix: 10);
    final max = int.tryParse(_maximum, radix: 10);
    final recommended = int.tryParse(_recommended, radix: 10);
    final valid =
        empty ||
        min != null &&
            min >= 1 &&
            (_maximum.isEmpty || max != null && max >= min) &&
            (_recommended.isEmpty ||
                recommended != null &&
                    recommended >= min &&
                    (max == null || recommended <= max));

    return DefaultTabController(
      length: 4,
      child: ResponsiveAlertDialog(
        title: Text(widget.name),
        constraints: const BoxConstraints(
          maxWidth: LeapBreakpoints.compact,
          maxHeight: 600,
        ),
        content: Column(
          children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                HorizontalTab(
                  icon: const Icon(PhosphorIconsLight.textT),
                  label: Text(AppLocalizations.of(context).general),
                ),
                HorizontalTab(
                  icon: const Icon(PhosphorIconsLight.users),
                  label: Text(AppLocalizations.of(context).teams),
                ),
                HorizontalTab(
                  icon: const Icon(PhosphorIconsLight.mapTrifold),
                  label: Text(AppLocalizations.of(context).tables),
                ),
                HorizontalTab(
                  icon: const Icon(PhosphorIconsLight.target),
                  label: Text(AppLocalizations.of(context).markers),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TabBarView(
                children: [
                  // Tab 1: General
                  ListView(
                    shrinkWrap: true,
                    children: [
                      BlocBuilder<EditorCubit, SetonixData>(
                        builder: (context, state) {
                          final scripts = state.getScripts().toList();
                          return DropdownMenu<String?>(
                            expandedInsets: EdgeInsets.zero,
                            label: Text(AppLocalizations.of(context).scripts),
                            initialSelection: value.script,
                            dropdownMenuEntries: [
                              DropdownMenuEntry(
                                value: null,
                                label: AppLocalizations.of(context).none,
                              ),
                              ...scripts.map(
                                (script) => DropdownMenuEntry(
                                  value: script,
                                  label: script,
                                ),
                              ),
                            ],
                            onSelected: (newScript) {
                              setState(() {
                                _value = value.copyWith(script: newScript);
                              });
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      Text(
                        loc.players,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          valid ? loc.playersHint : loc.invalidPlayerRange,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: valid
                                    ? null
                                    : Theme.of(context).colorScheme.error,
                              ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _playerField(
                        loc.minimumPlayers,
                        _minimum,
                        (v) => _minimum = v,
                      ),
                      const SizedBox(height: 8),
                      _playerField(
                        loc.maximumPlayers,
                        _maximum,
                        (v) => _maximum = v,
                      ),
                      const SizedBox(height: 8),
                      _playerField(
                        loc.recommendedPlayers,
                        _recommended,
                        (v) => _recommended = v,
                        last: true,
                      ),
                    ],
                  ),
                  // Tab 2: Teams
                  Stack(
                    children: [
                      ListView.builder(
                        itemCount: value.teams.length,
                        itemBuilder: (context, index) {
                          final teamId = value.teams.keys.elementAt(index);
                          final team = value.teams[teamId]!;
                          return ListTile(
                            title: Text(teamId),
                            subtitle: Text(team.description),
                            onTap: () async {
                              final cubit = context.read<EditorCubit>();
                              final result =
                                  await showDialog<MapEntry<String, GameTeam>>(
                                    context: context,
                                    builder: (context) => BlocProvider.value(
                                      value: cubit,
                                      child: _ModeTeamEditorDialog(
                                        initialId: teamId,
                                        initialTeam: team,
                                      ),
                                    ),
                                  );
                              if (result == null) return;
                              setState(() {
                                final newTeams = Map<String, GameTeam>.from(
                                  value.teams,
                                );
                                if (result.key != teamId) {
                                  newTeams.remove(teamId);
                                }
                                newTeams[result.key] = result.value;
                                _value = value.copyWith(teams: newTeams);
                              });
                            },
                            trailing: IconButton(
                              icon: const Icon(PhosphorIconsLight.trash),
                              onPressed: () {
                                setState(() {
                                  final newTeams = Map<String, GameTeam>.from(
                                    value.teams,
                                  );
                                  newTeams.remove(teamId);
                                  _value = value.copyWith(teams: newTeams);
                                });
                              },
                            ),
                          );
                        },
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: FloatingActionButton.extended(
                          onPressed: () async {
                            final cubit = context.read<EditorCubit>();
                            final result =
                                await showDialog<MapEntry<String, GameTeam>>(
                                  context: context,
                                  builder: (context) => BlocProvider.value(
                                    value: cubit,
                                    child: const _ModeTeamEditorDialog(),
                                  ),
                                );
                            if (result == null) return;
                            setState(() {
                              final newTeams = Map<String, GameTeam>.from(
                                value.teams,
                              );
                              newTeams[result.key] = result.value;
                              _value = value.copyWith(teams: newTeams);
                            });
                          },
                          icon: const Icon(PhosphorIconsLight.plus),
                          label: Text(LeapLocalizations.of(context).create),
                        ),
                      ),
                    ],
                  ),
                  // Tab 3: Tables
                  Stack(
                    children: [
                      ListView.builder(
                        itemCount: value.tables.length,
                        itemBuilder: (context, index) {
                          final tableId = value.tables.keys.elementAt(index);
                          final table = value.tables[tableId]!;
                          return ListTile(
                            title: Text(tableId),
                            onTap: () async {
                              final cubit = context.read<EditorCubit>();
                              final result =
                                  await showDialog<MapEntry<String, GameTable>>(
                                    context: context,
                                    builder: (context) => BlocProvider.value(
                                      value: cubit,
                                      child: _ModeTableEditorDialog(
                                        initialId: tableId,
                                        initialTable: table,
                                      ),
                                    ),
                                  );
                              if (result == null) return;
                              setState(() {
                                final newTables = Map<String, GameTable>.from(
                                  value.tables,
                                );
                                if (result.key != tableId) {
                                  newTables.remove(tableId);
                                }
                                newTables[result.key] = result.value;
                                _value = value.copyWith(tables: newTables);
                              });
                            },
                            trailing: IconButton(
                              icon: const Icon(PhosphorIconsLight.trash),
                              onPressed: () {
                                setState(() {
                                  final newTables = Map<String, GameTable>.from(
                                    value.tables,
                                  );
                                  newTables.remove(tableId);
                                  _value = value.copyWith(tables: newTables);
                                });
                              },
                            ),
                          );
                        },
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: FloatingActionButton.extended(
                          onPressed: () async {
                            final cubit = context.read<EditorCubit>();
                            final result =
                                await showDialog<MapEntry<String, GameTable>>(
                                  context: context,
                                  builder: (context) => BlocProvider.value(
                                    value: cubit,
                                    child: const _ModeTableEditorDialog(),
                                  ),
                                );
                            if (result == null) return;
                            setState(() {
                              final newTables = Map<String, GameTable>.from(
                                value.tables,
                              );
                              newTables[result.key] = result.value;
                              _value = value.copyWith(tables: newTables);
                            });
                          },
                          icon: const Icon(PhosphorIconsLight.plus),
                          label: Text(LeapLocalizations.of(context).create),
                        ),
                      ),
                    ],
                  ),
                  ModeMarkersEditor(
                    markers: value.markers,
                    onChanged: (markers) => setState(() {
                      _value = value.copyWith(markers: markers);
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: Text(AppLocalizations.of(context).cancel),
          ),
          ElevatedButton(
            onPressed: !valid
                ? null
                : () {
                    final players = empty
                        ? null
                        : ModePlayers(
                            min: min!,
                            max: max,
                            recommended: recommended,
                          );
                    context.read<EditorCubit>().setMode(
                      widget.name,
                      value.copyWith(players: players),
                    );
                    Navigator.of(context).pop();
                  },
            child: Text(loc.save),
          ),
        ],
      ),
    );
  }
}

class _ModeTeamEditorDialog extends StatefulWidget {
  final String? initialId;
  final GameTeam? initialTeam;

  const _ModeTeamEditorDialog({this.initialId, this.initialTeam});

  @override
  State<_ModeTeamEditorDialog> createState() => _ModeTeamEditorDialogState();
}

class _ModeTeamEditorDialogState extends State<_ModeTeamEditorDialog> {
  late String _id;
  late GameTeam _team;

  @override
  void initState() {
    super.initState();
    _id = widget.initialId ?? 'team_id';
    _team = widget.initialTeam ?? GameTeam();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveAlertDialog(
      title: Text(
        widget.initialId == null
            ? AppLocalizations.of(context).createTeam
            : AppLocalizations.of(context).editTeam,
      ),
      content: ListView(
        shrinkWrap: true,
        children: [
          TextFormField(
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context).teamId,
              filled: true,
            ),
            initialValue: _id,
            onChanged: (val) => _id = val,
          ),
          const SizedBox(height: 8),
          TextFormField(
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context).description,
              filled: true,
            ),
            initialValue: _team.description,
            onChanged: (val) =>
                setState(() => _team = _team.copyWith(description: val)),
          ),
          const SizedBox(height: 8),
          DropdownMenu<TeamColor?>(
            expandedInsets: EdgeInsets.zero,
            label: Text(AppLocalizations.of(context).color),
            initialSelection: _team.color,
            dropdownMenuEntries: [
              DropdownMenuEntry(
                value: null,
                label: AppLocalizations.of(context).none,
              ),
              ...TeamColor.values.map(
                (color) => DropdownMenuEntry(value: color, label: color.name),
              ),
            ],
            onSelected: (color) =>
                setState(() => _team = _team.copyWith(color: color)),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.of(context).cancel),
        ),
        ElevatedButton(
          onPressed: () {
            if (_id.isEmpty) return;
            Navigator.of(context).pop(MapEntry(_id, _team));
          },
          child: Text(AppLocalizations.of(context).save),
        ),
      ],
    );
  }
}

class _ModeTableEditorDialog extends StatefulWidget {
  final String? initialId;
  final GameTable? initialTable;

  const _ModeTableEditorDialog({this.initialId, this.initialTable});

  @override
  State<_ModeTableEditorDialog> createState() => _ModeTableEditorDialogState();
}

class _ModeTableEditorDialogState extends State<_ModeTableEditorDialog> {
  late String _id;
  late GameTable _table;

  @override
  void initState() {
    super.initState();
    _id = widget.initialId ?? 'table_id';
    _table = widget.initialTable ?? const GameTable();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveAlertDialog(
      title: Text(
        widget.initialId == null
            ? AppLocalizations.of(context).createTable
            : AppLocalizations.of(context).editTable,
      ),
      constraints: const BoxConstraints(maxWidth: LeapBreakpoints.compact),
      content: ListView(
        shrinkWrap: true,
        children: [
          TextFormField(
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context).tableId,
              filled: true,
            ),
            initialValue: _id,
            onChanged: (val) => _id = val,
          ),
          const SizedBox(height: 8),
          TextFormField(
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context).minCell,
              helperText: '(x, y)',
              filled: true,
            ),
            initialValue: _table.minCell?.toDisplayString(),
            onChanged: (value) => _updateCellBound(value, min: true),
          ),
          const SizedBox(height: 8),
          TextFormField(
            decoration: InputDecoration(
              labelText: AppLocalizations.of(context).maxCell,
              helperText: '(x, y)',
              filled: true,
            ),
            initialValue: _table.maxCell?.toDisplayString(),
            onChanged: (value) => _updateCellBound(value, min: false),
          ),
          const SizedBox(height: 8),
          BlocBuilder<EditorCubit, SetonixData>(
            builder: (context, state) {
              final backgrounds = state.getBackgrounds().toList();
              final currentBg = _table.background?.toString();
              return DropdownMenu<String?>(
                expandedInsets: EdgeInsets.zero,
                label: Text(AppLocalizations.of(context).backgrounds),
                initialSelection: backgrounds.contains(currentBg)
                    ? currentBg
                    : null,
                dropdownMenuEntries: [
                  DropdownMenuEntry(
                    value: null,
                    label: AppLocalizations.of(context).none,
                  ),
                  ...backgrounds.map(
                    (background) =>
                        DropdownMenuEntry(value: background, label: background),
                  ),
                ],
                onSelected: (background) => setState(() {
                  _table = _table.copyWith(
                    background: background == null
                        ? null
                        : ItemLocation.fromString(background),
                  );
                }),
              );
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.of(context).cancel),
        ),
        ElevatedButton(
          onPressed: () {
            if (_id.isEmpty) return;
            Navigator.of(context).pop(MapEntry(_id, _table));
          },
          child: Text(AppLocalizations.of(context).save),
        ),
      ],
    );
  }

  void _updateCellBound(String value, {required bool min}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _table = min
            ? _table.copyWith(minCell: null)
            : _table.copyWith(maxCell: null);
      });
      return;
    }
    try {
      final cell = VectorDefinition.fromDisplay(trimmed);
      setState(() {
        _table = min
            ? _table.copyWith(minCell: cell)
            : _table.copyWith(maxCell: cell);
      });
    } on FormatException {
      // Keep the last valid bound until the coordinate input is complete.
    } on RangeError {
      // Keep the last valid bound until the coordinate input is complete.
    }
  }
}
