import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/main.dart';
import 'package:setonix/pages/game/page.dart';
import 'package:setonix/pages/home/create.dart';
import 'package:setonix/pages/home/header.dart';
import 'package:setonix/pages/home/play.dart';
import 'package:setonix/pages/home/recent.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix/widgets/game_mode.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

class _Window extends Fake implements Window {
  late FutureOr<void> Function(WindowEvent) onEvent;
  bool disposed = false;

  @override
  ListenerId addListener(FutureOr<void> Function(WindowEvent) callback) {
    onEvent = callback;
    return 1;
  }

  @override
  bool removeListener(ListenerId listenerId) => listenerId == 1;

  @override
  void dispose() => disposed = true;

  Future<void> requestClose(EventRequest request) async {
    await onEvent(WindowCloseRequestedEvent(windowId: 1, request: request));
  }
}

class _CloseRequest extends Fake implements EventRequest {
  bool cancelled = false;

  @override
  bool cancel() => cancelled = true;
}

class _DataSystem extends Fake implements TypedKeyFileSystem<SetonixData> {
  final files = <FileSystemFile<SetonixData>>[];
  final savedPath = Completer<String>();
  final writes = <String>[];
  final creations = <String>[];
  Future<SetonixData?> Function(String)? read;
  Completer<void>? allowWrite;
  SetonixData? savedData;

  @override
  Future<void> initialize({bool force = false}) async {}

  @override
  Future<List<FileSystemFile<SetonixData>>> getFiles() async => files;

  @override
  Stream<List<FileSystemFile<SetonixData>>> fetchFiles() => Stream.value(files);

  @override
  Future<SetonixData?> getFile(String key) async => await read?.call(key);

  @override
  Future<void> updateFile(String key, SetonixData data) async {
    writes.add(key);
    await allowWrite?.future;
  }

  @override
  Future<String> findAvailableKey(String path) async => '$path (1)';

  @override
  Future<String> createFile(String key, SetonixData data) {
    creations.add(key);
    savedData = data;
    return savedPath.future;
  }
}

class _FileSystem extends Fake implements SetonixFileSystem {
  @override
  final _DataSystem worldSystem = _DataSystem();

  @override
  final _DataSystem templateSystem = _DataSystem();

  @override
  Future<Iterable<SetonixFile>> getPacks({
    bool fetchCore = true,
    bool force = false,
  }) async => [];

  @override
  Future<SetonixFile> fetchCorePack() async =>
      SetonixFile(Uint8List(0), 'core');

  @override
  Future<List<SetonixAccount>> getAccounts([List<String>? names]) async => [];
}

void main() {
  Widget app(GoRouter router, _FileSystem fileSystem) =>
      RepositoryProvider<SetonixFileSystem>.value(
        value: fileSystem,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            LeapLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );

  Future<Widget> provideGameDependencies(
    _FileSystem fileSystem,
    Widget child,
  ) async {
    SharedPreferences.setMockInitialValues({
      'showIntro': false,
      'nativeTitleBar': true,
    });
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = NetworkService(settings);
    addTearDown(settings.close);
    addTearDown(network.dispose);
    return RepositoryProvider<SetonixFileSystem>.value(
      value: fileSystem,
      child: RepositoryProvider<NetworkService>.value(
        value: network,
        child: BlocProvider.value(value: settings, child: child),
      ),
    );
  }

  GoRouter gameRouter({Window? window}) {
    final router = GoRouter(
      initialLocation: '/game/Saved',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home screen')),
        ),
        GoRoute(
          path: '/game/:name',
          builder: (_, state) => GamePage(
            name: state.pathParameters['name'],
            getWindow: () => window,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    return router;
  }

  testWidgets('system Back can leave a game while its file is loading', (
    tester,
  ) async {
    final read = Completer<SetonixData?>();
    final fileSystem = _FileSystem();
    fileSystem.worldSystem.read = (_) => read.future;
    final router = gameRouter();
    await tester.pumpWidget(
      await provideGameDependencies(fileSystem, app(router, fileSystem)),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Home screen'), findsOneWidget);

    read.complete(SetonixData.empty());
    await tester.pumpAndSettle();
    expect(fileSystem.worldSystem.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a missing saved game can be left without recreating it', (
    tester,
  ) async {
    final fileSystem = _FileSystem();
    final router = gameRouter();
    await tester.pumpWidget(
      await provideGameDependencies(fileSystem, app(router, fileSystem)),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(
      find.textContaining('Saved game "Saved" was not found.'),
      findsOneWidget,
    );

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Home screen'), findsOneWidget);
    expect(fileSystem.worldSystem.writes, isEmpty);
  });

  testWidgets('Back from an open game waits for its save before going Home', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fileSystem = _FileSystem();
    fileSystem.worldSystem.read = (_) async =>
        SetonixData.empty().setMetadata(const FileMetadata(name: 'Open world'));
    final router = gameRouter();
    await tester.pumpWidget(
      await provideGameDependencies(fileSystem, app(router, fileSystem)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open world'), findsOneWidget);

    final allowWrite = fileSystem.worldSystem.allowWrite = Completer<void>();
    addTearDown(() {
      if (!allowWrite.isCompleted) allowWrite.complete();
    });
    expect(await tester.binding.handlePopRoute(), isTrue);
    for (var i = 0; i < 200 && fileSystem.worldSystem.writes.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(fileSystem.worldSystem.writes, contains('Saved'));
    expect(router.routeInformationProvider.value.uri.path, '/game/Saved');

    allowWrite.complete();
    for (
      var i = 0;
      i < 200 && find.text('Home screen').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Home screen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the app switches worlds when the game route changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fileSystem = _FileSystem();
    fileSystem.worldSystem.read = (name) async =>
        SetonixData.empty().setMetadata(FileMetadata(name: 'World $name'));
    final setonix = SetonixApp();
    await tester.pumpWidget(await provideGameDependencies(fileSystem, setonix));
    final router =
        tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
            as GoRouter;
    router.go('/game/First');
    await tester.pumpAndSettle();
    expect(find.text('World First'), findsOneWidget);

    router.go('/game/Second');
    await tester.pumpAndSettle();
    expect(find.text('World Second'), findsOneWidget);
    expect(find.text('World First'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop Close takes priority while Back is saving the game', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final window = _Window();
    final fileSystem = _FileSystem();
    fileSystem.worldSystem.read = (_) async =>
        SetonixData.empty().setMetadata(const FileMetadata(name: 'Open world'));
    final router = gameRouter(window: window);
    await tester.pumpWidget(
      await provideGameDependencies(fileSystem, app(router, fileSystem)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open world'), findsOneWidget);

    final allowWrite = fileSystem.worldSystem.allowWrite = Completer<void>();
    addTearDown(() {
      if (!allowWrite.isCompleted) allowWrite.complete();
    });
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    final request = _CloseRequest();
    var finished = false;
    final closing = window.requestClose(request).then((_) => finished = true);
    await tester.pump();
    expect(finished, isFalse);
    final duplicate = _CloseRequest();
    await window.requestClose(duplicate);
    expect(duplicate.cancelled, isTrue);

    allowWrite.complete();
    for (
      var i = 0;
      i < 200 &&
          !finished &&
          router.routeInformationProvider.value.uri.path != '/';
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(finished, isTrue);
    await closing;
    expect(request.cancelled, isFalse);
    expect(router.routeInformationProvider.value.uri.path, '/game/Saved');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(window.disposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final customOnly in [false, true]) {
    testWidgets('creation opens the saved path (customOnly: $customOnly)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fileSystem = _FileSystem();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (context) => CreateDialog(customOnly: customOnly),
                ),
                child: const Text('New world'),
              ),
            ),
          ),
          GoRoute(
            name: 'game',
            path: '/game/:name',
            builder: (context, state) =>
                Scaffold(body: Text('Opened: ${state.pathParameters['name']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(app(router, fileSystem));
      await tester.tap(find.text('New world'));
      await tester.pumpAndSettle();

      expect(find.byType(CreateDialog), findsOneWidget);
      final create = find.descendant(
        of: find.byWidgetPredicate((widget) => widget is FilledButton),
        matching: find.text('Create'),
      );
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(fileSystem.worldSystem.savedData, isNull);

      await tester.enterText(find.byType(TextFormField).first, 'New world');
      await tester.tap(create);
      await tester.pump();
      expect(
        fileSystem.worldSystem.savedData?.getMetadata()?.name,
        'New world',
      );
      expect(router.routeInformationProvider.value.uri.path, '/');

      // Storage may choose a different key when the name already exists.
      fileSystem.worldSystem.savedPath.complete('/New world (1)');
      await tester.pumpAndSettle();
      expect(find.text('Opened: New world (1)'), findsOneWidget);
      expect(
        router.routeInformationProvider.value.uri.path,
        '/game/New%20world%20(1)',
      );
      expect(find.byType(CreateDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final fromHome in [true, false]) {
    final source = fromHome ? 'empty home' : 'Start tab';
    testWidgets('one tap starts a uniquely named sandbox from $source', (
      tester,
    ) async {
      tester.view.physicalSize = Size(fromHome ? 390 : 1200, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fileSystem = _FileSystem();
      final worlds = fileSystem.worldSystem;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: fromHome
                  ? const RecentHomeView()
                  : TextButton(
                      onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (_) => const CreateDialog(),
                      ),
                      child: const Text('Singleplayer'),
                    ),
            ),
          ),
          GoRoute(
            name: 'game',
            path: '/game/:name',
            builder: (_, state) =>
                Text('Opened: ${state.pathParameters['name']}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        await provideGameDependencies(fileSystem, app(router, fileSystem)),
      );
      if (!fromHome) await tester.tap(find.text('Singleplayer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sandbox'));
      await tester.tap(find.text('Sandbox'));
      await tester.pump();
      expect(worlds.creations, ['Sandbox (1)']);
      final data = worlds.savedData!;
      expect(data.getMetadata()?.name, 'Sandbox (1)');
      expect(data.getInfoOrDefault().packs, [kCorePackId]);
      expect(data.getInfoOrDefault().gameMode, isNull);
      expect(
        data.getTableOrDefault().background,
        ItemLocation(kCorePackId, 'grid'),
      );
      worlds.savedPath.complete('/Sandbox (1)');
      await tester.pumpAndSettle();
      expect(find.text('Opened: Sandbox (1)'), findsOneWidget);
      expect(find.byType(CreateDialog), findsNothing);
    });
  }

  testWidgets('recent saved paths produce game URLs that survive reload', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(settings.close);
    await settings.addRecentGame('/Saved game', Uri.file('/Saved game'));
    final fileSystem = _FileSystem();

    GoRouter createRouter({String? initialLocation}) => GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(body: RecentHomeView()),
        ),
        GoRoute(
          name: 'game',
          path: '/game/:name',
          builder: (context, state) =>
              Scaffold(body: Text('Opened: ${state.pathParameters['name']}')),
        ),
      ],
    );

    final router = createRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider.value(value: settings, child: app(router, fileSystem)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameModeTile));
    await tester.pumpAndSettle();
    final location = router.routeInformationProvider.value.uri;
    expect(location.path, '/game/Saved%20game');

    final reloaded = createRouter(initialLocation: location.toString());
    addTearDown(reloaded.dispose);
    await tester.pumpWidget(app(reloaded, fileSystem));
    await tester.pumpAndSettle();
    expect(find.text('Opened: Saved game'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent multiplayer games reopen their server address', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(settings.close);
    final address = Uri.parse('ws://example.com:28006/table');
    await settings.addRecentGame('Remote table', address);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: RecentHomeView()),
        ),
        GoRoute(
          name: 'connect',
          path: '/connect',
          builder: (_, _) => const Scaffold(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider.value(value: settings, child: app(router, _FileSystem())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameModeTile));
    await tester.pumpAndSettle();

    final location = router.routeInformationProvider.value.uri;
    expect(location.path, '/connect');
    expect(location.queryParameters, {
      'address': address.toString(),
      'secure': 'false',
    });
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 1200.0]) {
    testWidgets('saved games are reachable from home at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsCubit(await SharedPreferences.getInstance());
      addTearDown(settings.close);
      final fileSystem = _FileSystem();
      fileSystem.worldSystem.files.add(
        FileSystemFile(
          const AssetLocation(path: 'My table'),
          data: SetonixData.empty().setMetadata(
            const FileMetadata(name: 'My table'),
          ),
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(
              body: SingleChildScrollView(
                child: Column(children: [HeaderHomeView(), RecentHomeView()]),
              ),
            ),
          ),
          GoRoute(
            path: '/games',
            builder: (context, state) => const Scaffold(body: PlayView()),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        BlocProvider.value(value: settings, child: app(router, fileSystem)),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(HeaderHomeView),
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        ),
        findsNothing,
      );
      await tester.ensureVisible(find.byTooltip('Games'));
      await tester.tap(find.byTooltip('Games'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/games');
      await tester.tap(find.byType(GameModeTile));
      await tester.pumpAndSettle();
      expect(find.text('My table'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
