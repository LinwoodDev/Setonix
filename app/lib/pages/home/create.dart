import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/pages/home/quick_game.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/api/open.dart';
import 'package:setonix/api/save.dart';
import 'package:setonix/helpers/game_mode.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/widgets/game_mode.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:rxdart/rxdart.dart';

class SandboxStartTile extends StatefulWidget {
  final bool closeDialog;

  const SandboxStartTile({super.key, this.closeDialog = false});

  @override
  State<SandboxStartTile> createState() => _SandboxStartTileState();
}

class _SandboxStartTileState extends State<SandboxStartTile> {
  bool _creating = false;

  Future<void> _start() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      await startQuickGame(context, null, closeDialog: widget.closeDialog);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card.filled(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      contentPadding: const EdgeInsetsDirectional.only(end: 20),
      leading: const GameModeThumbnail(sandbox: true),
      title: Text(AppLocalizations.of(context).sandbox),
      trailing: _creating
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(),
            )
          : const Icon(PhosphorIconsFill.play),
      onTap: _creating ? null : _start,
    ),
  );
}

class CreateDialog extends StatefulWidget {
  final PackItem<GameMode>? initialModeTemplate;
  final bool lockedModeSelection;
  final bool customOnly;

  const CreateDialog({
    super.key,
    this.initialModeTemplate,
    this.lockedModeSelection = false,
    this.customOnly = false,
  });

  @override
  State<CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<CreateDialog>
    with TickerProviderStateMixin {
  late final TabController _tabController, _customTabController;
  final PageController _pageController = PageController(keepPage: true);
  final GlobalKey _pageKey = GlobalKey();
  final TextEditingController _nameController = TextEditingController(),
      _descriptionController = TextEditingController();
  late final TypedKeyFileSystem<SetonixData> _templateSystem;
  late final SetonixFileSystem _fileSystem;
  late Stream<List<FileSystemFile<SetonixData>>> _templatesStream;
  late final Future<Iterable<SetonixFile>> _packsFuture;
  late Future<List<PackItem<GameMode>>> _modesFuture = _loadGameModes();

  String? _selectedTemplate;
  PackItem<BackgroundTranslation>? _background;
  PackItem<GameMode>? _selectedModeTemplate;
  List<String>? _selectedPacks;

  bool _infoView = false;
  bool _creating = false;

  Future<void> _launch(Future<void> Function() start) async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      await start();
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _fileSystem = context.read<SetonixFileSystem>();
    _templateSystem = _fileSystem.templateSystem;
    _templatesStream = ValueConnectableStream(_loadTemplates()).autoConnect();
    _packsFuture = _fileSystem.getPacks();
    _selectedModeTemplate = widget.initialModeTemplate;
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.customOnly ? 1 : 0,
    );
    _customTabController = TabController(length: 2, vsync: this);
  }

  void _reloadTemplates() => setState(
    () =>
        _templatesStream = ValueConnectableStream(_loadTemplates())
            .autoConnect(),
  );

  Stream<List<FileSystemFile<SetonixData>>> _loadTemplates() async* {
    await _templateSystem.initialize();
    yield* _templateSystem.fetchFiles();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _customTabController.dispose();
    _pageController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < LeapBreakpoints.medium;
    final lockedMode =
        widget.lockedModeSelection && _selectedModeTemplate != null;
    final showSelectionPane = !lockedMode;
    final customOnly = widget.customOnly;
    final customSelection = Column(
      children: [
        TabBar.secondary(
          tabs: [
            HorizontalTab(
              label: Text(AppLocalizations.of(context).packs),
              icon: const Icon(PhosphorIconsLight.package),
            ),
            HorizontalTab(
              label: Text(AppLocalizations.of(context).configuration),
              icon: const Icon(PhosphorIconsLight.wrench),
            ),
          ],
          tabAlignment: TabAlignment.center,
          controller: _customTabController,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: TabBarView(
              controller: _customTabController,
              children: [
                _CustomCreateView(
                  packsFuture: _packsFuture,
                  selectedPacksId: _selectedPacks,
                  onPacksSelected: (value) => setState(() {
                    _selectedPacks = value;
                    _modesFuture = _loadGameModes();
                    if (_background != null &&
                        !_selectedPacks!.contains(_background!.namespace)) {
                      _background = null;
                    }
                    if (_selectedModeTemplate != null &&
                        !_selectedPacks!.contains(
                          _selectedModeTemplate!.namespace,
                        )) {
                      _selectedModeTemplate = null;
                    }
                  }),
                ),
                ListView(
                  children: [
                    ListTile(
                      title: Text(AppLocalizations.of(context).background),
                      subtitle: _background == null
                          ? null
                          : Text(_background!.item.name),
                      onTap: _showBackgroundPicker,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final selections = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!lockedMode && !customOnly) ...[
          TabBar(
            controller: _tabController,
            indicatorSize: TabBarIndicatorSize.tab,
            tabs: [
              HorizontalTab(
                icon: const PhosphorIcon(PhosphorIconsLight.gameController),
                label: Text(AppLocalizations.of(context).start),
              ),
              HorizontalTab(
                icon: const PhosphorIcon(PhosphorIconsLight.globe),
                label: Text(AppLocalizations.of(context).custom),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Expanded(
          child: customOnly
              ? customSelection
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _TemplateAndModeCreateView(
                      templatesStream: _templatesStream,
                      modesFuture: _modesFuture,
                      onQuickPlay: (mode) => _launch(
                        () => startQuickGame(context, mode, closeDialog: true),
                      ),
                      selectedTemplate: _selectedTemplate,
                      selectedModeTemplate: _selectedModeTemplate,
                      onTemplateSelected: (entry) => setState(() {
                        _selectedTemplate = entry.fileName;
                        _selectedModeTemplate = null;
                      }),
                      onTemplateDeleted: (entry) async {
                        await _templateSystem.deleteFile(entry.path);
                        if (!mounted) return;
                        if (_selectedTemplate == entry.fileName) {
                          _selectedTemplate = null;
                        }
                        _reloadTemplates();
                      },
                      onModeSelected: (entry) => setState(() {
                        _selectedModeTemplate = entry;
                        _selectedTemplate = null;
                      }),
                    ),
                    customSelection,
                  ],
                ),
        ),
      ],
    );
    final details = ListView(
      children: [
        Text(
          AppLocalizations.of(context).details,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 16),
        TextFormField(
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).optionalName,
            hintText: AppLocalizations.of(context).automaticGameName,
            filled: true,
          ),
          controller: _nameController,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        TextFormField(
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).optionalDescription,
            hintText: AppLocalizations.of(context).enterDescription,
            border: const OutlineInputBorder(),
          ),
          controller: _descriptionController,
          minLines: 3,
          maxLines: 5,
        ),
      ],
    );
    return ResponsiveAlertDialog(
      title: Text(LeapLocalizations.of(context).create),
      constraints: BoxConstraints(
        maxWidth: showSelectionPane
            ? LeapBreakpoints.expanded
            : LeapBreakpoints.medium,
        maxHeight: 700,
      ),
      content: AbsorbPointer(
        absorbing: _creating,
        child: showSelectionPane
            ? IndexedStack(
                index: isMobile ? 0 : 1,
                key: _pageKey,
                children: [
                  PageView(
                    controller: _pageController,
                    children: [selections, details],
                    onPageChanged: (value) =>
                        setState(() => _infoView = value.toInt() == 1),
                  ),
                  Row(
                    children: [
                      Expanded(child: selections),
                      const SizedBox(width: 16),
                      const VerticalDivider(),
                      const SizedBox(width: 16),
                      Expanded(child: details),
                    ],
                  ),
                ],
              )
            : details,
      ),
      headerActions: [
        IconButton(
          onPressed: () =>
              importFile(context, _fileSystem).then((_) => _reloadTemplates()),
          tooltip: AppLocalizations.of(context).import,
          icon: const Icon(PhosphorIconsLight.arrowSquareIn),
        ),
      ],
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.of(context).pop(false),
          label: Text(AppLocalizations.of(context).cancel),
          icon: const Icon(PhosphorIconsLight.prohibit),
        ),
        if (showSelectionPane && isMobile && !_infoView) ...[
          FilledButton.icon(
            icon: const Icon(PhosphorIconsBold.arrowRight),
            label: Text(AppLocalizations.of(context).next),
            onPressed: () => _pageController.nextPage(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
            ),
          ),
        ] else ...[
          if (showSelectionPane && isMobile)
            ElevatedButton.icon(
              icon: const Icon(PhosphorIconsBold.arrowLeft),
              label: Text(AppLocalizations.of(context).back),
              onPressed: () => _pageController.previousPage(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOut,
              ),
            ),
          FilledButton.icon(
            onPressed: _creating
                ? null
                : () => _launch(() async {
                    final name = _nameController.text.trim();
                    final description = _descriptionController.text;
                    final packs =
                        _selectedPacks ??
                        (await _packsFuture).map((e) => e.identifier).toList();
                    final selected = _tabController.index == 0
                        ? _selectedTemplate
                        : null;
                    var template = selected == null
                        ? null
                        : await _templateSystem.getFile(selected);
                    final templateName = template == null ? null : selected;
                    template ??= _selectedModeTemplate == null
                        ? createSandbox(packs)
                        : SetonixData.fromMode(
                            _selectedModeTemplate,
                            packs: packs.toSet(),
                          );
                    if (_background != null) {
                      template = template.setTable(
                        template.getTableOrDefault().copyWith(
                          background: _background!.location,
                        ),
                      );
                    }
                    if (!context.mounted) return;
                    await saveAndPlay(
                      context,
                      template,
                      name: name.isEmpty
                          ? templateName ??
                                getGameModeLabel(context, _selectedModeTemplate)
                          : name,
                      automaticName: name.isEmpty,
                      description: description,
                      closeDialog: true,
                    );
                  }),
            label: Text(LeapLocalizations.of(context).create),
            icon: const Icon(PhosphorIconsLight.plus),
          ),
        ],
      ],
    );
  }

  Future<void> _showBackgroundPicker() async {
    List<PackItem<BackgroundDefinition>> backgrounds = [];
    final packs =
        _selectedPacks ??
        (await _packsFuture).map((e) => e.identifier).toList();
    for (final name in packs) {
      final pack = await _fileSystem.getPack(name);
      if (pack == null) continue;
      final backgroundItems = pack.load().getBackgroundItems(name);
      backgrounds.addAll(backgroundItems);
    }
    if (!mounted) return;
    showLeapBottomSheet(
      context: context,
      titleBuilder: (context) => Text(AppLocalizations.of(context).background),
      childrenBuilder: (context) => backgrounds
          .sorted((a, b) => b.item.priority.compareTo(a.item.priority))
          .map((entry) {
            final translations = entry.pack.getTranslationsStore(
              getLocale: () => Localizations.localeOf(context).languageCode,
            );
            final translation = translations.getBackgroundTranslation(entry.id);
            return ListTile(
              title: Text(translation.name),
              subtitle: translation.description == null
                  ? null
                  : Text(translation.description!),
              onTap: () {
                setState(() {
                  _background = entry.withItem(translation);
                });
                Navigator.of(context).pop();
              },
              selected: _background?.location == entry.location,
            );
          })
          .toList(),
    );
  }

  Future<List<PackItem<GameMode>>> _loadGameModes() async {
    final modes = <PackItem<GameMode>>[];
    final packs =
        _selectedPacks ??
        (await _packsFuture).map((e) => e.identifier).toList();
    for (final name in packs) {
      final pack = await _fileSystem.getPack(name);
      if (pack == null) continue;
      final data = pack.load();
      modes.addAll(
        data.getModes().map((id) => data.getModeItem(id, name)).nonNulls,
      );
    }
    return modes;
  }
}

class _TemplateAndModeCreateView extends StatelessWidget {
  final Stream<List<FileSystemFile<SetonixData>>> templatesStream;
  final Future<List<PackItem<GameMode>>> modesFuture;
  final ValueChanged<PackItem<GameMode>?> onQuickPlay;
  final String? selectedTemplate;
  final PackItem<GameMode>? selectedModeTemplate;
  final ValueChanged<FileSystemFile<SetonixData>> onTemplateSelected;
  final Future<void> Function(FileSystemFile<SetonixData> entry)
  onTemplateDeleted;
  final ValueChanged<PackItem<GameMode>> onModeSelected;

  const _TemplateAndModeCreateView({
    required this.templatesStream,
    required this.modesFuture,
    required this.onQuickPlay,
    required this.selectedTemplate,
    required this.selectedModeTemplate,
    required this.onTemplateSelected,
    required this.onTemplateDeleted,
    required this.onModeSelected,
  });

  @override
  Widget build(BuildContext context) {
    String packName(PackItem<GameMode> mode) {
      final metadata = mode.pack.getMetadata();
      final name = metadata?.name ?? '';
      return name.isNotEmpty ? name : mode.namespace;
    }

    return Material(
      type: MaterialType.transparency,
      child: StreamBuilder(
        stream: templatesStream,
        builder: (context, snapshot) {
          final templates = snapshot.data;
          if (templates == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return FutureBuilder(
            future: modesFuture,
            builder: (context, modesSnapshot) {
              if (!modesSnapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final choices = gameModeChoices(context, modesSnapshot.data!);
              final templatePlayers = {
                if (templates.isNotEmpty)
                  for (final choice in choices)
                    choice.mode.location.toString(): choice.mode.item.players,
              };
              return GameModeSearch(
                modeCount: choices.length + templates.length,
                playerFilters: choices.any((c) => c.mode.item.players != null),
                builder: (filters) {
                  final loc = AppLocalizations.of(context);
                  final sandbox = filters.matches(loc.sandbox);
                  final modes = choices
                      .where(
                        (c) => filters.matches(
                          c.label,
                          c.description,
                          c.mode.item.players,
                        ),
                      )
                      .toList();
                  final saved = templates.where((t) {
                    final id = t.data?.getInfoOrDefault().gameMode;
                    return filters.matches(
                      t.pathWithoutLeadingSlash,
                      null,
                      templatePlayers[id?.toString()],
                    );
                  }).toList();
                  return CustomScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (filters.controls case final controls?)
                        SliverToBoxAdapter(child: controls),
                      if (!sandbox && modes.isEmpty && saved.isEmpty)
                        SliverToBoxAdapter(child: filters.empty(context)),
                      GameModeGrid(
                        itemCount: modes.length + (sandbox ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (sandbox && index == 0) {
                            return GameModeTile(
                              sandbox: true,
                              showPlayers: true,
                              mode: null,
                              label: loc.sandbox,
                              onTap: () => onQuickPlay(null),
                              onPlay: () => onQuickPlay(null),
                            );
                          }
                          final choice = modes[index - (sandbox ? 1 : 0)];
                          return GameModeTile(
                            key: ValueKey(choice.mode.location.toString()),
                            showPlayers: true,
                            label: choice.label,
                            subtitle: choice.description,
                            mode: choice.mode,
                            packName: packName(choice.mode),
                            selected:
                                selectedModeTemplate?.location ==
                                    choice.mode.location &&
                                selectedTemplate == null,
                            onTap: () => onModeSelected(choice.mode),
                            onPlay: () => onQuickPlay(choice.mode),
                          );
                        },
                      ),
                      if (saved.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: _CreateSectionHeader(
                            icon: PhosphorIconsLight.folder,
                            label: loc.templates,
                          ),
                        ),
                        SliverList.builder(
                          itemCount: saved.length,
                          itemBuilder: (context, index) {
                            final entry = saved[index];

                            final name = entry.pathWithoutLeadingSlash;
                            return ListTile(
                              leading: const Icon(PhosphorIconsLight.file),
                              title: Text(name),
                              trailing: MenuAnchor(
                                builder: defaultMenuButton(),
                                menuChildren: [
                                  MenuItemButton(
                                    leadingIcon: const Icon(
                                      PhosphorIconsLight.export,
                                    ),
                                    child: Text(
                                      AppLocalizations.of(context).export,
                                    ),
                                    onPressed: () => exportData(
                                      context,
                                      entry.data!,
                                      entry.fileName,
                                    ),
                                  ),
                                  MenuItemButton(
                                    leadingIcon: const Icon(
                                      PhosphorIconsLight.trash,
                                    ),
                                    child: Text(
                                      AppLocalizations.of(context).delete,
                                    ),
                                    onPressed: () => onTemplateDeleted(entry),
                                  ),
                                ],
                              ),
                              selected:
                                  selectedTemplate == name &&
                                  selectedModeTemplate == null,
                              onTap: () => onTemplateSelected(entry),
                            );
                          },
                        ),
                      ],
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _CreateSectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;

  const _CreateSectionHeader({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 18, 16, 6),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Text(label, style: Theme.of(context).textTheme.titleSmall),
        ],
      ),
    );
  }
}

class _CustomCreateView extends StatelessWidget {
  final Future<Iterable<SetonixFile>> packsFuture;
  final List<String>? selectedPacksId;
  final void Function(List<String>) onPacksSelected;

  const _CustomCreateView({
    required this.packsFuture,
    required this.selectedPacksId,
    required this.onPacksSelected,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Iterable<SetonixFile>>(
      future: packsFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final allPacks = snapshot.data!.toList();
        final addedPacks =
            selectedPacksId
                ?.map(
                  (e) => allPacks.firstWhereOrNull(
                    (element) => element.identifier == e,
                  ),
                )
                .nonNulls
                .toList() ??
            allPacks;
        final notAdded = allPacks
            .where((e) => !(selectedPacksId?.contains(e.identifier) ?? true))
            .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ReorderableListView.builder(
                itemCount: addedPacks.length,
                shrinkWrap: true,
                itemBuilder: (context, index) {
                  final item = addedPacks[index];
                  final id = item.identifier;
                  final pack = item.load();
                  return ListTile(
                    title: Text(
                      pack.getMetadata()?.name ??
                          AppLocalizations.of(context).unnamed,
                    ),
                    subtitle: Text(id),
                    key: ObjectKey(id),
                    leading: IconButton.outlined(
                      icon: const Icon(PhosphorIconsLight.minus),
                      onPressed: () {
                        final newSelected = addedPacks
                            .map((e) => e.identifier)
                            .where((e) => e != pack.identifier)
                            .toList();
                        onPacksSelected(newSelected);
                      },
                    ),
                  );
                },
                onReorderItem: (int oldIndex, int newIndex) {
                  final newSelected = addedPacks
                      .map((e) => e.identifier)
                      .toList();
                  final item = newSelected.removeAt(oldIndex);
                  newSelected.insert(newIndex, item);
                  onPacksSelected(newSelected);
                },
              ),
            ),
            SizedBox(
              height: 42,
              child: ElevatedButton.icon(
                icon: const Icon(PhosphorIconsLight.plus),
                label: Text(AppLocalizations.of(context).addPack),
                onPressed: notAdded.isEmpty
                    ? null
                    : () {
                        showLeapBottomSheet(
                          context: context,
                          titleBuilder: (context) =>
                              Text(AppLocalizations.of(context).addPack),
                          childrenBuilder: (context) => notAdded.map((e) {
                            return ListTile(
                              title: Text(
                                e.load().getMetadata()?.name ??
                                    AppLocalizations.of(context).unnamed,
                              ),
                              subtitle: Text(e.identifier),
                              onTap: () {
                                Navigator.of(context).pop();
                                onPacksSelected([
                                  ...?selectedPacksId,
                                  e.identifier,
                                ]);
                              },
                            );
                          }).toList(),
                        );
                      },
              ),
            ),
          ],
        );
      },
    );
  }
}
