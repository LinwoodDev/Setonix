import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flame/game.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_leap/material_leap.dart';
import 'package:setonix/api/open.dart';
import 'package:setonix/api/swamp.dart';
import 'package:setonix/pages/game/auth.dart';
import 'package:setonix/pages/game/dialog.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/local.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/board/game.dart';
import 'package:setonix/pages/game/chat.dart';
import 'package:setonix/pages/game/drawer.dart';
import 'package:setonix/pages/game/error.dart';
import 'package:setonix/pages/game/filter.dart';
import 'package:setonix/pages/game/multiplayer/dialog.dart';
import 'package:setonix/pages/game/multiplayer/players.dart';
import 'package:setonix/pages/game/multiplayer/swamp_token.dart';
import 'package:setonix/pages/game/notes.dart';
import 'package:setonix/pages/game/note_content.dart';
import 'package:setonix/pages/game/notes_panel.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:window_manager/window_manager.dart';

class GamePage extends StatefulWidget {
  final String? name;
  final String? address;
  final bool secure;
  final SetonixData? data;
  @visibleForTesting
  final Window? Function()? getWindow;

  const GamePage({
    super.key,
    this.name,
    this.data,
    this.address,
    this.secure = true,
    this.getWindow,
  });

  @override
  State<GamePage> createState() => _GamePageState();
}

typedef Blocs = (MultiplayerCubit, WorldBloc);

enum _GamePanel { chat, players }

class _GamePageState extends State<GamePage> with WidgetsBindingObserver {
  static final _windowCloseListeners = <_GamePageState>{};
  Window? _window;
  ListenerId? _windowListener;

  Future<Blocs?>? _bloc;
  Future<Blocs>? _initializingBlocs;
  Future<void>? _closeFuture;
  Future<bool>? _exitFuture;
  bool _leaving = false;
  bool _windowCloseRequested = false;
  _GamePanel? _panel;
  bool _notesOpen = true;
  BoardGame? _game;
  final ContextMenuController _contextMenuController = ContextMenuController();
  final FocusNode _focusNode = FocusNode();
  final GlobalKey<ScaffoldState> _gameScaffoldKey = GlobalKey();
  final GlobalKey _notesReaderKey = GlobalKey();

  String? _trimmedOrNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  String _displayLabelFromPath(String value) {
    final normalized = value.replaceAll('\\', '/');
    final segments = normalized
        .split('/')
        .where((segment) => segment.isNotEmpty);
    return segments.isEmpty ? value : segments.last;
  }

  String _resolvePageTitle(BuildContext context, ClientWorldState state) {
    final metadataName = _trimmedOrNull(state.metadata.name);
    if (metadataName != null) return metadataName;

    final gameName = _trimmedOrNull(state.name);
    if (gameName != null) return _displayLabelFromPath(gameName);

    final address = _trimmedOrNull(widget.address);
    if (address != null) {
      final uri = Uri.tryParse(address);
      final host = _trimmedOrNull(uri?.host);
      if (host != null) return host;
      return address;
    }

    return AppLocalizations.of(context).game;
  }

  bool get _canInterceptWindowClose =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_canInterceptWindowClose) {
      _window = widget.getWindow?.call() ?? WindowManager.instance.getCurrent();
      if (_window != null) {
        _windowCloseListeners.add(this);
        _windowListener = _window!.addListener(_onWindowEvent);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _leaving) return;
      setState(() {
        // The FutureBuilder subscribes on the next frame. Mark errors handled
        // immediately so an invalid address cannot escape before that frame.
        _bloc = _loadTable()..ignore();
      });
    });
  }

  Future<void> _closeBlocs() {
    return _closeFuture ??= () async {
      Blocs? bloc;
      try {
        bloc = await _initializingBlocs;
      } catch (_) {
        // Initialization releases its blocs before reporting the error.
        return;
      }
      if (bloc == null) return;
      await bloc.$2.close();
      await bloc.$1.close();
    }();
  }

  Future<bool> _prepareExit() {
    // Back and the native Close button can request exit during the same save.
    if (_exitFuture case final pending?) return pending;
    setState(() => _leaving = true);
    return _exitFuture = () async {
      try {
        await _closeBlocs();
        return mounted;
      } catch (error) {
        _closeFuture = null;
        _exitFuture = null;
        if (mounted) {
          setState(() => _leaving = false);
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(error.toString())));
        }
        return false;
      }
    }();
  }

  Future<void> _goHome() => _leaveGame();

  Future<void> _leaveGame({bool back = false, Object? result}) async {
    if (_leaving) return;
    final route = ModalRoute.of(context);
    if (!await _prepareExit() ||
        !mounted ||
        _windowCloseRequested ||
        route?.isCurrent == false) {
      return;
    }
    final router = GoRouter.of(context);
    if (back && router.canPop()) {
      router.pop(result);
    } else {
      router.go('/');
    }
  }

  void _openMultiplayer(BuildContext context) {
    final multiplayer = context.read<MultiplayerCubit>();
    final world = context.read<WorldBloc>();
    showDialog(
      context: context,
      builder: (context) => MultiBlocProvider(
        providers: [
          BlocProvider.value(value: multiplayer),
          BlocProvider.value(value: world),
        ],
        child: const MultiplayerDialog(),
      ),
    );
  }

  void _openNotes(BuildContext context) {
    final world = context.read<WorldBloc>();
    showDialog<void>(
      context: context,
      builder: (context) =>
          BlocProvider.value(value: world, child: const GameNotesDialog()),
    );
  }

  void _toggleNotes() => setState(() => _notesOpen = !_notesOpen);

  void _togglePanel(_GamePanel panel) {
    setState(() => _panel = _panel == panel ? null : panel);
    if (_panel != _GamePanel.chat) _focusNode.requestFocus();
  }

  bool _closePanel() {
    if (_panel == null) return false;
    _togglePanel(_panel!);
    return true;
  }

  void _showGameMenu(BuildContext context, BoardGame game) {
    if (_leaving) return;
    final multiplayer = context.read<MultiplayerCubit>();
    final world = context.read<WorldBloc>();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.66),
      builder: (menuContext) => MultiBlocProvider(
        providers: [
          BlocProvider.value(value: multiplayer),
          BlocProvider.value(value: world),
        ],
        child: GameMenuDialog(
          game: game,
          onHome: () async {
            Navigator.of(menuContext).pop();
            await _goHome();
          },
        ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _leaving = true;
      unawaited(_closeBlocs());
    }
  }

  Future<void> _onWindowEvent(WindowEvent event) async {
    if (event is! WindowCloseRequestedEvent ||
        _windowCloseListeners.lastOrNull != this) {
      return;
    }
    if (_windowCloseRequested) {
      event.request.cancel();
      return;
    }
    // The native close request waits for this callback to finish saving.
    _windowCloseRequested = true;
    try {
      if (!await _prepareExit()) event.request.cancel();
    } catch (_) {
      event.request.cancel();
      rethrow;
    } finally {
      _windowCloseRequested = false;
    }
  }

  Future<void> _authenticateSwamp(MultiplayerCubit cubit, Uri uri) async {
    final saved = await swampTokenStorage.join.read(uri);
    if (!mounted || _leaving || cubit.isClosed) return;
    final token = await showSwampJoinTokenDialog(
      context,
      uri,
      savedToken: saved,
    );
    if (!mounted || _leaving || cubit.isClosed) return;
    if (token == null) return _leaveGame(back: true);

    await cubit.connectSwamp(uri, accessToken: token.value);
    if (!mounted || _leaving || !cubit.isConnected) return;
    if (!await swampTokenStorage.join.save(uri, token) &&
        mounted &&
        !_leaving) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).swampTokenStorageFailed),
        ),
      );
    }
  }

  Future<Blocs> _initBloc([SetonixData? data]) async {
    final address = widget.address;
    final uri = address == null
        ? null
        : gameServerAddress(address, widget.secure);
    final cubit = MultiplayerCubit(
      context.read<NetworkService>(),
      onSwampGuestRejected: _authenticateSwamp,
    );
    final world = WorldBloc(
      multiplayer: cubit,
      fileSystem: context.read<SetonixFileSystem>(),
      name: widget.name,
      data: data,
      colorScheme: Theme.of(context).colorScheme,
      gameState: address == null ? GameState.play : GameState.configuration,
    );
    final settings = context.read<SettingsCubit>();
    try {
      await world.state.assetManager.loadPacks();
      if (uri != null) {
        await world.init(localPlayer: false);
        if (mounted && !_leaving) unawaited(cubit.connect(uri));
      } else {
        await world.init();
      }
      final name = world.state.name;
      if (name != null && mounted && !_leaving) {
        unawaited(settings.addRecentGame(name, uri ?? Uri.file(name)));
      }
      return (cubit, world);
    } catch (_) {
      await world.close();
      await cubit.close();
      rethrow;
    }
  }

  Future<Blocs?> _loadTable() async {
    if (widget.address != null) {
      return _initializingBlocs = _initBloc();
    }
    final worldSystem = context.read<SetonixFileSystem>().worldSystem;
    final name = widget.name;
    final data =
        widget.data ?? (name == null ? null : await worldSystem.getFile(name));
    if (!mounted || _leaving) return null;
    if (data == null && name != null) {
      throw SavedGameNotFound(name);
    }
    return _initializingBlocs = _initBloc(data);
  }

  @override
  Future<void> didChangeDependencies() async {
    super.didChangeDependencies();

    final nextColorScheme = Theme.of(context).colorScheme;
    Blocs? bloc;
    try {
      bloc = await _bloc;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (nextColorScheme != bloc?.$2.state.colorScheme) {
      bloc?.$2.process(ColorSchemeChanged(nextColorScheme));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_windowListener case final listener?) {
      _windowCloseListeners.remove(this);
      _window?.removeListener(listener);
      _window?.dispose();
    }
    super.dispose();
    _focusNode.dispose();
    unawaited(_closeBlocs());
  }

  Widget _handleBack({required Widget child}) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (didPop) return;
      if (_game?.dismissDialog() == true) return;
      if (_closePanel()) return;
      unawaited(_leaveGame(back: true, result: result));
    },
    child: AbsorbPointer(absorbing: _leaving, child: child),
  );

  Widget _buildLoading() => _handleBack(
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => _leaveGame(back: true)),
      ),
      body: const Center(child: CircularProgressIndicator()),
    ),
  );

  Widget _buildError({
    required MultiplayerDisconnectedState state,
    required VoidCallback onReconnect,
  }) => _handleBack(
    child: GameErrorView(
      state: state,
      onReconnect: onReconnect,
      onHome: _goHome,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Blocs?>(
      future: _bloc,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _buildError(
            state: MultiplayerDisconnectedState(error: snapshot.error),
            onReconnect: () => setState(() {
              _closeFuture = null;
              _initializingBlocs = null;
              _bloc = _loadTable()..ignore();
            }),
          );
        }
        if (!snapshot.hasData) {
          return _buildLoading();
        }
        final bloc = snapshot.data!;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _contextMenuController.remove(),
          child: MultiBlocProvider(
            providers: [
              BlocProvider.value(value: bloc.$1),
              BlocProvider.value(value: bloc.$2),
            ],
            child: BlocBuilder<MultiplayerCubit, MultiplayerState>(
              buildWhen: (previous, current) =>
                  previous is MultiplayerDisconnectedState !=
                      current is MultiplayerDisconnectedState ||
                  previous is MultiplayerConnectingState !=
                      current is MultiplayerConnectingState,
              builder: (context, state) {
                if (state is MultiplayerConnectingState) {
                  _game = null;
                  return _buildLoading();
                }
                if (state is MultiplayerDisconnectedState) {
                  _game = null;
                  return _buildError(
                    state: state,
                    onReconnect: bloc.$1.reconnect,
                  );
                }
                late final BoardGame game;
                game = _game ??= BoardGame(
                  bloc: context.read<WorldBloc>(),
                  settingsCubit: context.read<SettingsCubit>(),
                  contextMenuController: _contextMenuController,
                  onEscape: () {
                    if (!_closePanel()) _showGameMenu(context, game);
                  },
                  onChat: () => _togglePanel(_GamePanel.chat),
                );
                return _handleBack(
                  child: Scaffold(
                    key: _gameScaffoldKey,
                    appBar: WindowTitleBar<SettingsCubit, SetonixSettings>(
                      leading: IconButton(
                        onPressed: () => _showGameMenu(context, game),
                        tooltip: '${AppLocalizations.of(context).game} (Esc)',
                        icon: const PhosphorIcon(PhosphorIconsLight.list),
                      ),
                      title: BlocBuilder<WorldBloc, ClientWorldState>(
                        buildWhen: (previous, current) =>
                            previous.metadata.name != current.metadata.name ||
                            previous.name != current.name,
                        builder: (context, state) =>
                            Text(_resolvePageTitle(context, state)),
                      ),
                      height: 50,
                      actions: [
                        BlocBuilder<WorldBloc, ClientWorldState>(
                          buildWhen: (previous, current) =>
                              previous.showHand != current.showHand ||
                              previous.selectedCell != current.selectedCell ||
                              previous.world.toolbar.editable !=
                                  current.world.toolbar.editable,
                          builder: (context, state) {
                            if (!state.world.toolbar.editable) {
                              return const SizedBox.shrink();
                            }
                            final editing =
                                state.showHand && state.selectedCell == null;
                            return IconButton.filledTonal(
                              onPressed: () {
                                context.read<WorldBloc>().process(
                                  HandChanged.toggle(),
                                );
                                _focusNode.requestFocus();
                              },
                              isSelected: editing,
                              icon: Icon(
                                editing
                                    ? PhosphorIconsFill.plusCircle
                                    : PhosphorIconsLight.plusCircle,
                              ),
                              tooltip: editing
                                  ? '${AppLocalizations.of(context).exitEditMode} (Tab)'
                                  : '${AppLocalizations.of(context).enterEditMode} (Tab)',
                            );
                          },
                        ),
                        IconButton(
                          onPressed: () => _togglePanel(_GamePanel.players),
                          isSelected: _panel == _GamePanel.players,
                          tooltip: AppLocalizations.of(context).players,
                          icon: const PhosphorIcon(PhosphorIconsLight.users),
                          selectedIcon: const PhosphorIcon(
                            PhosphorIconsFill.users,
                          ),
                        ),
                        IconButton(
                          onPressed: _toggleNotes,
                          isSelected: _notesOpen,
                          tooltip: AppLocalizations.of(context).notes,
                          icon: const PhosphorIcon(PhosphorIconsLight.file),
                          selectedIcon: const PhosphorIcon(
                            PhosphorIconsFill.file,
                          ),
                        ),
                        GameChatButton(
                          open: _panel == _GamePanel.chat,
                          onPressed: () => _togglePanel(_GamePanel.chat),
                        ),
                      ],
                    ),
                    body: BlocBuilder<WorldBloc, ClientWorldState>(
                      buildWhen: (previous, current) =>
                          previous.world.gameState != current.world.gameState ||
                          previous.showHand != current.showHand ||
                          previous.data != current.data ||
                          previous.info.homeNote != current.info.homeNote ||
                          previous.world.toolbar != current.world.toolbar,
                      builder: (context, state) {
                        final showPluginSystemNote =
                            !isPluginSystemInitialized &&
                            !state.multiplayer.isClient &&
                            state.world.info.gameMode != null;
                        final showNotesSheet =
                            _notesOpen &&
                            MediaQuery.sizeOf(context).width < 900 &&
                            state.world.gameState != GameState.configuration;
                        final content = Row(
                          children: [
                            Expanded(
                              child: Center(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    if (state.world.gameState ==
                                        GameState.configuration)
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          CircularProgressIndicator(),
                                          const SizedBox(height: 16),
                                          Text(
                                            AppLocalizations.of(context)
                                                .configuringGame,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium,
                                          ),
                                        ],
                                      )
                                    else
                                      game.listenForPointerInput(
                                        GameWidget(
                                          game: game,
                                          focusNode: _focusNode,
                                          initialActiveOverlays: ['filter'],
                                          overlayBuilderMap: {
                                            'filter': (context, game) =>
                                                GameFilterView(),
                                          },
                                        ),
                                      ),
                                    if (state.world.gameState !=
                                        GameState.configuration)
                                      Positioned(
                                        top: 12,
                                        left: 64,
                                        right: 64,
                                        child: Center(
                                          child: BlocBuilder<WorldBloc, ClientWorldState>(
                                            buildWhen: (previous, current) =>
                                                previous
                                                    .world
                                                    .toolbar
                                                    .actions !=
                                                current.world.toolbar.actions,
                                            builder: (context, state) {
                                              final actions = state
                                                  .world
                                                  .toolbar
                                                  .actions
                                                  .where(
                                                    (action) =>
                                                        action.showInToolbar,
                                                  )
                                                  .toList();
                                              if (actions.isEmpty) {
                                                return const SizedBox.shrink();
                                              }
                                              return Material(
                                                elevation: 4,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .surfaceContainerHigh
                                                    .withValues(alpha: 0.94),
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                clipBehavior: Clip.antiAlias,
                                                child: SingleChildScrollView(
                                                  scrollDirection:
                                                      Axis.horizontal,
                                                  padding: const EdgeInsets.all(
                                                    6,
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: actions
                                                        .map(
                                                          (action) => Padding(
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal: 3,
                                                                ),
                                                            child: FilledButton.tonal(
                                                              onPressed:
                                                                  action.enabled
                                                                  ? () => context
                                                                        .read<
                                                                          WorldBloc
                                                                        >()
                                                                        .process(
                                                                          ToolbarActionRequest(
                                                                            action.id,
                                                                          ),
                                                                        )
                                                                  : null,
                                                              child: Text(
                                                                action.label,
                                                              ),
                                                            ),
                                                          ),
                                                        )
                                                        .toList(),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    if (state.world.gameState !=
                                        GameState.configuration)
                                      GameChatOverlay(
                                        open: _panel == _GamePanel.chat,
                                        handVisible: state.showHand,
                                        onClose: _closePanel,
                                      ),
                                    if (showPluginSystemNote)
                                      Positioned(
                                        left: 16,
                                        right: 16,
                                        top: 16,
                                        child: SafeArea(
                                          child: Align(
                                            alignment: Alignment.topCenter,
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 560,
                                              ),
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .surfaceContainerHigh,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .outlineVariant,
                                                  ),
                                                ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 10,
                                                      ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      PhosphorIcon(
                                                        PhosphorIconsLight.info,
                                                        size: 18,
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Flexible(
                                                        child: Text(
                                                          'Scripted game mode unavailable: plugin system failed to load.',
                                                          style:
                                                              Theme.of(context)
                                                                  .textTheme
                                                                  .bodySmall
                                                                  ?.copyWith(
                                                                    color: Theme.of(
                                                                      context,
                                                                    ).colorScheme.onSurfaceVariant,
                                                                  ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    AuthGameView(),
                                  ],
                                ),
                              ),
                            ),
                            if (_notesOpen &&
                                MediaQuery.sizeOf(context).width >= 900 &&
                                state.world.gameState !=
                                    GameState.configuration)
                              SizedBox(
                                width: 320,
                                child: GameNotesPanel(
                                  readerKey: _notesReaderKey,
                                  onClose: () =>
                                      setState(() => _notesOpen = false),
                                  onManage: () => _openNotes(context),
                                ),
                              ),
                          ],
                        );
                        return Stack(
                          children: [
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: showNotesSheet
                                    ? GameNotesSheet.collapsedHeight +
                                          MediaQuery.paddingOf(context).bottom
                                    : 0,
                              ),
                              child: content,
                            ),
                            if (showNotesSheet)
                              Positioned.fill(
                                child: GameNotesSheet(
                                  readerKey: _notesReaderKey,
                                  data: state.data,
                                  homeNote: state.info.homeNote,
                                  editable: state.world.toolbar.editable,
                                  actions: state.world.toolbar.actions,
                                  onAction: (id) => processNoteAction(
                                    context.read<WorldBloc>(),
                                    id,
                                  ),
                                  onClose: () =>
                                      setState(() => _notesOpen = false),
                                  onManage: () => _openNotes(context),
                                ),
                              ),
                            if (_panel == _GamePanel.players)
                              GamePlayersOverlay(
                                onClose: _closePanel,
                                onMultiplayer: () {
                                  _closePanel();
                                  _openMultiplayer(context);
                                },
                              ),
                            if (state.world.gameState == GameState.play)
                              const Positioned.fill(child: GameDialogOverlay()),
                          ],
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
