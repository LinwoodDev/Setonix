import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/api/open.dart';
import 'package:setonix/api/save.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/widgets/game_mode.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:rxdart/rxdart.dart';

SetonixData _sandbox(List<String> packs) {
  final data = SetonixData.empty().setInfo(GameInfo(packs: packs));
  if (!packs.contains(kCorePackId)) return data;
  return data.setTable(
    GameTable(background: ItemLocation(kCorePackId, 'grid')),
  );
}

Future<void> _saveAndPlay(
  BuildContext context,
  SetonixData data, {
  required String name,
  String description = '',
  required bool closeDialog,
}) async {
  final worlds = context.read<SetonixFileSystem>().worldSystem;
  final path = await worlds.createFile(
    name,
    data.setMetadata(
      FileMetadata(
        name: name,
        description: description,
        type: SetonixFileType.game,
      ),
    ),
  );
  if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
  final router = GoRouter.of(context);
  if (closeDialog) Navigator.of(context).pop(true);
  router.goNamed(
    'game',
    pathParameters: {'name': AssetLocation(path: path).pathWithoutLeadingSlash},
  );
}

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
      final worlds = context.read<SetonixFileSystem>().worldSystem;
      final label = AppLocalizations.of(context).sandbox;
      await worlds.initialize();
      final path = await worlds.findAvailableKey('/$label');
      if (!mounted) return;
      await _saveAndPlay(
        context,
        _sandbox(const [kCorePackId]),
        name: AssetLocation(path: path).pathWithoutLeadingSlash,
        closeDialog: widget.closeDialog,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(error.toString())));
      }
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
  final GlobalKey<FormState> _formKey = GlobalKey();
  final TextEditingController _nameController = TextEditingController(),
      _descriptionController = TextEditingController();
  late final TypedKeyFileSystem<SetonixData> _templateSystem;
  late final SetonixFileSystem _fileSystem;
  late Stream<List<FileSystemFile<SetonixData>>> _templatesStream;
  late final Future<Iterable<SetonixFile>> _packsFuture;

  String? _selectedTemplate;
  PackItem<BackgroundTranslation>? _background;
  PackItem<GameMode>? _selectedModeTemplate;
  List<String>? _selectedPacks;

  bool _infoView = false;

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
                      loadGameModes: _loadGameModes,
                      selectedTemplate: _selectedTemplate,
                      selectedModeTemplate: _selectedModeTemplate,
                      onTemplateSelected: (entry) => setState(() {
                        _selectedTemplate = entry.fileName;
                        _selectedModeTemplate = null;
                      }),
                      onTemplateDeleted: (entry) async {
                        await _templateSystem.deleteFile(entry.path);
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
            labelText: AppLocalizations.of(context).name,
            hintText: AppLocalizations.of(context).enterName,
            filled: true,
          ),
          controller: _nameController,
          textInputAction: TextInputAction.next,
          validator: (value) {
            if (value?.trim().isEmpty ?? true) {
              return LeapLocalizations.of(context).shouldNotEmpty;
            }
            return null;
          },
        ),
        const SizedBox(height: 16),
        TextFormField(
          decoration: InputDecoration(
            labelText: AppLocalizations.of(context).description,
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
      content: Form(
        key: _formKey,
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
            onPressed: () async {
              if (!(_formKey.currentState?.validate() ?? false)) return;
              final name = _nameController.text.trim();
              final description = _descriptionController.text;
              final packs =
                  _selectedPacks ??
                  (await _packsFuture).map((e) => e.identifier).toList();
              var template =
                  _selectedTemplate != null && _tabController.index == 0
                  ? await _templateSystem.getFile(_selectedTemplate!)
                  : null;
              template ??= _selectedModeTemplate == null
                  ? _sandbox(packs)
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
              await _saveAndPlay(
                context,
                template,
                name: name,
                description: description,
                closeDialog: true,
              );
            },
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
  final Future<List<PackItem<GameMode>>> Function() loadGameModes;
  final String? selectedTemplate;
  final PackItem<GameMode>? selectedModeTemplate;
  final ValueChanged<FileSystemFile<SetonixData>> onTemplateSelected;
  final Future<void> Function(FileSystemFile<SetonixData> entry)
  onTemplateDeleted;
  final ValueChanged<PackItem<GameMode>> onModeSelected;

  const _TemplateAndModeCreateView({
    required this.templatesStream,
    required this.loadGameModes,
    required this.selectedTemplate,
    required this.selectedModeTemplate,
    required this.onTemplateSelected,
    required this.onTemplateDeleted,
    required this.onModeSelected,
  });

  @override
  Widget build(BuildContext context) {
    String modeName(PackItem<GameMode> mode) {
      final translations = mode.pack.getTranslationsStore(
        getLocale: () => Localizations.localeOf(context).languageCode,
      );
      return translations.getModeTranslation(mode.id).name;
    }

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
            future: loadGameModes(),
            builder: (context, modesSnapshot) {
              if (!modesSnapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final modes = modesSnapshot.data!;
              return ListView(
                children: [
                  const SandboxStartTile(closeDialog: true),
                  if (modes.isNotEmpty) ...[
                    ...modes
                        .sorted((a, b) => modeName(a).compareTo(modeName(b)))
                        .map((entry) {
                          return ListTile(
                            leading: const Icon(
                              PhosphorIconsLight.gameController,
                            ),
                            title: Text(modeName(entry)),
                            subtitle: Text(packName(entry)),
                            selected:
                                selectedModeTemplate?.location ==
                                    entry.location &&
                                selectedTemplate == null,
                            onTap: () => onModeSelected(entry),
                          );
                        }),
                  ],
                  if (templates.isNotEmpty) ...[
                    _CreateSectionHeader(
                      icon: PhosphorIconsLight.folder,
                      label: AppLocalizations.of(context).templates,
                    ),
                    ...templates.map((entry) {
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
                              child: Text(AppLocalizations.of(context).export),
                              onPressed: () => exportData(
                                context,
                                entry.data!,
                                entry.fileName,
                              ),
                            ),
                            MenuItemButton(
                              leadingIcon: const Icon(PhosphorIconsLight.trash),
                              child: Text(AppLocalizations.of(context).delete),
                              onPressed: () => onTemplateDeleted(entry),
                            ),
                          ],
                        ),
                        selected:
                            selectedTemplate == name &&
                            selectedModeTemplate == null,
                        onTap: () => onTemplateSelected(entry),
                      );
                    }),
                  ],
                ],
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
