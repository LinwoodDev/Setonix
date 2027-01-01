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
import 'package:setonix/pages/home/page.dart';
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
  final packs = <SetonixFile>[];

  @override
  final _DataSystem worldSystem = _DataSystem();

  @override
  final _DataSystem templateSystem = _DataSystem();

  @override
  Future<Iterable<SetonixFile>> getPacks({
    bool fetchCore = true,
    bool force = false,
  }) async => packs;

  @override
  Future<SetonixFile?> getPack(String packId) async =>
      packs.where((file) => file.identifier == packId).firstOrNull;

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

  testWidgets(
    'phone pickers show player ranges separately from optional descriptions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const description =
          'Clear the pyramid by matching pairs or removing a king on its own.';
      const recommendation = 'Recommended for 3 players';
      const tooltip = 'Players · 2–4\n$recommendation';
      final pack = SetonixData.empty()
          .setMetadata(const FileMetadata(name: 'Table games'))
          .setMode('a', GameMode())
          .setMode(
            'b',
            GameMode(players: ModePlayers(min: 2, max: 4, recommended: 3)),
          )
          .setMode('c', GameMode(players: ModePlayers(min: 1, max: 1)))
          .setMode('d', GameMode(players: ModePlayers(min: 1)))
          .setTranslation(
            PackTranslation(
              modes: {
                'a': ModeTranslation(name: 'Plain'),
                'b': ModeTranslation(name: 'Cards', description: description),
                'c': ModeTranslation(name: 'Patience'),
                'd': ModeTranslation(name: 'Open'),
              },
            ),
          );
      final fileSystem = _FileSystem()
        ..packs.add(SetonixFile(pack.exportAsBytes(), kCorePackId));
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: PlayView()),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(app(router, fileSystem));
      await tester.pumpAndSettle();
      final tiles = tester.widgetList<GameModeTile>(find.byType(GameModeTile));
      expect(find.byType(SearchBar), findsNothing);
      expect(tiles.map((tile) => tile.label), [
        'Cards',
        'Open',
        'Patience',
        'Plain',
        'Sandbox',
      ]);
      expect(tiles.map((tile) => tile.subtitle), [
        description,
        null,
        null,
        null,
        null,
      ]);
      expect(find.byType(GameModePlayerCount), findsNWidgets(3));
      expect(find.text('1'), findsOneWidget);
      expect(find.text('1+'), findsOneWidget);
      final rangeTooltip = find.ancestor(
        of: find.text('2–4'),
        matching: find.byType(Tooltip),
      );
      expect(tester.widget<Tooltip>(rangeTooltip).message, tooltip);
      expect(tester.widget<Text>(find.text('2–4')).semanticsLabel, tooltip);
      expect(tester.widget<Text>(find.text(description)).maxLines, isNull);
      expect(tester.getSize(find.text(description)).height, greaterThan(32));
      expect(
        tester.getBottomLeft(find.text(description)).dy,
        lessThan(tester.getBottomLeft(find.byType(GameModeTile).first).dy),
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      Finder inDialog(String text) => find.descendant(
        of: find.byType(CreateDialog),
        matching: find.text(text),
      );
      expect(inDialog('Table games'), findsNWidgets(4));
      for (final range in ['1', '1+', '2–4']) {
        expect(inDialog(range), findsOneWidget);
      }
      expect(tester.widget<Text>(inDialog(description)).maxLines, isNull);
      expect(tester.getSize(inDialog(description)).height, greaterThan(32));
      expect(inDialog('Sandbox'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cards'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(description)).maxLines, isNull);
      expect(find.text('2–4'), findsOneWidget);
      expect(find.text(recommendation), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('large pickers find games by title or variant on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final translations = {
      'crazy': ModeTranslation(
        name: 'Crazy Eights',
        description: 'Shed your hand or switch to Mau-Mau',
      ),
      'old': ModeTranslation(
        name: 'Old Maid',
        description: 'Avoid the odd card in Schwarzer Peter',
      ),
      for (var i = 0; i < 10; i++) 'game$i': ModeTranslation(name: 'Game $i'),
    };
    var pack = SetonixData.empty();
    for (final id in translations.keys) {
      pack = pack.setMode(id, GameMode());
    }
    pack = pack.setTranslation(PackTranslation(modes: translations));
    final fileSystem = _FileSystem()
      ..packs.add(SetonixFile(pack.exportAsBytes(), kCorePackId));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: PlayView()),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(app(router, fileSystem));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<GameModeTile>(find.byType(GameModeTile)).first.sandbox,
      isTrue,
    );
    await tester.enterText(find.byType(SearchBar), '  MAU mau  ');
    await tester.pumpAndSettle();
    expect(
      tester.widget<GameModeTile>(find.byType(GameModeTile)).label,
      'Crazy Eights',
    );
    await tester.enterText(find.byType(SearchBar), 'unknown');
    await tester.pumpAndSettle();
    expect(find.text('There are no games available'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Sandbox'), findsOneWidget);

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    Finder inDialog(Finder finder) =>
        find.descendant(of: find.byType(CreateDialog), matching: finder);
    final field = inDialog(find.byType(SearchBar));
    await tester.enterText(field, 'Schwarzer Peter');
    await tester.pumpAndSettle();
    expect(inDialog(find.text('Old Maid')), findsOneWidget);
    expect(inDialog(find.text('Crazy Eights')), findsNothing);
    await tester.enterText(field, 'cRaZy');
    await tester.pumpAndSettle();
    expect(inDialog(find.text('Crazy Eights')), findsOneWidget);
    expect(inDialog(find.text('Old Maid')), findsNothing);
    await tester.tap(inDialog(find.text('Crazy Eights')));
    await tester.pumpAndSettle();
    expect(tester.widget<SearchBar>(field).controller!.text, 'cRaZy');
    expect(tester.takeException(), isNull);
  });

  _FileSystem pickerFiles({int extraModes = 0}) {
    final modes = {
      'poker': GameMode(players: ModePlayers(min: 1, max: 3)),
      'pairs': GameMode(players: ModePlayers(min: 1)),
      'chess': GameMode(players: ModePlayers(min: 2, max: 2)),
      'bridge': GameMode(players: ModePlayers(min: 1, max: 4)),
      for (var i = 0; i < extraModes; i++) 'game$i': GameMode(),
    };
    var pack = SetonixData.empty();
    for (final entry in modes.entries) {
      pack = pack.setMode(entry.key, entry.value);
    }
    pack = pack.setTranslation(
      PackTranslation(
        modes: {
          'poker': ModeTranslation(
            name: 'Poker',
            description: 'Hold’em and Omaha',
          ),
          'pairs': ModeTranslation(name: 'Pairs'),
          'chess': ModeTranslation(name: 'Chess'),
          'bridge': ModeTranslation(name: 'Bridge'),
          for (var i = 0; i < extraModes; i++)
            'game$i': ModeTranslation(name: 'Test $i'),
        },
      ),
    );
    return _FileSystem()
      ..packs.add(SetonixFile(pack.exportAsBytes(), kCorePackId));
  }

  Future<void> openPicker(
    WidgetTester tester,
    _FileSystem files,
    Size size,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: HomeViewPage(view: HomeView.games)),
        ),
        GoRoute(
          name: 'game',
          path: '/game/:name',
          builder: (_, state) =>
              Scaffold(body: Text('Opened: ${state.pathParameters['name']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(app(router, files));
    await tester.pumpAndSettle();
  }

  _FileSystem pokerSaves() {
    final files = pickerFiles();
    for (final name in ['Poker', 'Poker (1)', 'Poker night']) {
      files.worldSystem.files.add(
        FileSystemFile(
          AssetLocation(path: '/$name'),
          data: SetonixData.empty()
              .setInfo(GameInfo(gameMode: ItemLocation(kCorePackId, 'poker')))
              .setMetadata(FileMetadata(name: name)),
        ),
      );
    }
    return files;
  }

  testWidgets('recent games do not repeat the title of automatic saves', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(settings.close);
    final files = pokerSaves();
    for (final file in files.worldSystem.files) {
      await settings.addRecentGame(file.path, Uri.file(file.path));
    }
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: RecentHomeView()),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider.value(value: settings, child: app(router, files)),
    );
    await tester.pumpAndSettle();
    expect(
      {
        for (final tile in tester.widgetList<GameModeTile>(
          find.byType(GameModeTile),
        ))
          tile.label: tile.subtitle,
      },
      {'Poker': null, 'Poker (1)': null, 'Poker night': 'Poker'},
    );
  });

  testWidgets('saved games show the mode once and retain the actual save key', (
    tester,
  ) async {
    await openPicker(tester, pokerSaves(), const Size(1024, 880));
    await tester.tap(find.text('Poker'));
    await tester.pumpAndSettle();
    expect(find.text('Poker'), findsOneWidget);
    expect(find.text('Quick game'), findsOneWidget);
    expect(find.text('Poker night'), findsOneWidget);
    await tester.tap(find.text('Quick game (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Opened: Poker (1)'), findsOneWidget);
  });

  for (final width in [320.0, 1440.0]) {
    testWidgets('game headers keep previews, full text and controls at $width', (
      tester,
    ) async {
      const title = 'Pirates of the Indigo Archipelago and the Lost Fleet';
      const description =
          'Work with your crew to recover the lost fleet, exchange supplies '
          'with the other captains and return to the island before the tide turns.';
      final pack = SetonixData.empty()
          .setMode(
            'fleet',
            GameMode(
              preview: 'textures/fleet.png',
              players: ModePlayers(min: 1, max: 4, recommended: 3),
            ),
          )
          .setMode('race', GameMode(preview: 'textures/race.png'))
          .setMode('whist', GameMode(preview: 'textures/whist.png'))
          .setTranslation(
            PackTranslation(
              modes: {
                'fleet': ModeTranslation(name: title, description: description),
                'race': ModeTranslation(name: 'Race'),
                'whist': ModeTranslation(name: 'Whist'),
              },
            ),
          );
      final files = _FileSystem()
        ..packs.add(SetonixFile(pack.exportAsBytes(), kCorePackId));
      await openPicker(tester, files, Size(width, 800));
      expect(find.text('Select a game'), findsOneWidget);
      final catalogPreviews = find.byElementPredicate(
        (element) =>
            element.widget is GameModeThumbnail &&
            element.findAncestorWidgetOfExactType<GameModeTile>() == null,
      );
      final ids = tester
          .widgetList<GameModeThumbnail>(catalogPreviews)
          .map((preview) => preview.mode?.id);
      expect(ids, unorderedEquals(['fleet', 'race', 'whist']));

      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      final preview = tester.widget<GameModeThumbnail>(
        find.byType(GameModeThumbnail),
      );
      expect(preview.sandbox, isFalse);
      expect(preview.mode?.location, ItemLocation(kCorePackId, 'fleet'));
      expect(preview.mode?.item.preview, 'textures/fleet.png');
      for (final text in [title, description]) {
        final label = tester.widget<Text>(find.text(text));
        expect(label.maxLines, isNull);
        expect(label.overflow, isNot(TextOverflow.ellipsis));
      }
      expect(find.text('1–4'), findsOneWidget);
      expect(find.text('Recommended for 3 players'), findsOneWidget);
      for (final control in [
        find.text('Play'),
        find.text('Create'),
        find.text('Saved games'),
        find.byTooltip('Import'),
        find.byTooltip('Back'),
      ]) {
        await tester.ensureVisible(control);
        await tester.pumpAndSettle();
        expect(control.hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Select a game'), findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(files.worldSystem.creations, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Play from a saved-games header starts the displayed mode directly',
    (tester) async {
      final files = pickerFiles();
      await openPicker(tester, files, const Size(390, 844));
      await tester.tap(find.text('Poker'));
      await tester.pumpAndSettle();
      final preview = tester.widget<GameModeThumbnail>(
        find.byType(GameModeThumbnail),
      );
      expect(preview.mode?.id, 'poker');
      await tester.tap(find.text('Play'));
      await tester.tap(find.text('Play'));
      await tester.pump();
      expect(find.byType(CreateDialog), findsNothing);
      expect(files.worldSystem.creations, ['Poker (1)']);
      expect(
        files.worldSystem.savedData!.getInfoOrDefault().gameMode,
        preview.mode?.location,
      );
      files.worldSystem.savedPath.complete('/saved-poker');
      await tester.pumpAndSettle();
      expect(find.text('Opened: saved-poker'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final fromCreate in [false, true]) {
    testWidgets('one-tap Play creates only one game (Create: $fromCreate)', (
      tester,
    ) async {
      final files = pickerFiles();
      await openPicker(tester, files, const Size(390, 844));
      if (fromCreate) {
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
      }
      final play = find.descendant(
        of: find.byType(fromCreate ? CreateDialog : PlayView),
        matching: find.byTooltip('Play Poker'),
      );
      await tester.ensureVisible(play);
      await tester.pumpAndSettle();
      await tester.tap(play);
      await tester.tap(play);
      await tester.pump();
      final worlds = files.worldSystem;
      expect(worlds.creations, ['Poker (1)']);
      expect(
        worlds.savedData!.getInfoOrDefault().gameMode,
        ItemLocation(kCorePackId, 'poker'),
      );
      expect(worlds.savedData!.getMetadata()!.name, 'Poker (1)');
      worlds.savedPath.complete('/saved-poker');
      await tester.pumpAndSettle();
      expect(find.text('Opened: saved-poker'), findsOneWidget);
      expect(find.byType(CreateDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final name in ['', 'Friday cards']) {
    testWidgets('mode details allow an optional custom name "$name"', (
      tester,
    ) async {
      final files = pickerFiles();
      await openPicker(tester, files, const Size(1100, 800));
      await tester.tap(find.text('Poker'));
      await tester.pumpAndSettle();
      expect(find.text('Play'), findsOneWidget);
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      if (name.isNotEmpty) {
        await tester.enterText(find.byType(TextFormField).first, name);
        await tester.enterText(find.byType(TextFormField).last, 'Omaha');
      }
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate((widget) => widget is FilledButton),
          matching: find.text('Create'),
        ),
      );
      await tester.pump();
      final worlds = files.worldSystem;
      expect(worlds.creations, [name.isEmpty ? 'Poker (1)' : name]);
      expect(
        worlds.savedData!.getMetadata()!.description,
        name.isEmpty ? '' : 'Omaha',
      );
      expect(
        worlds.savedData!.getInfoOrDefault().gameMode,
        ItemLocation(kCorePackId, 'poker'),
      );
      worlds.savedPath.complete('/saved-world');
      await tester.pumpAndSettle();
      expect(find.text('Opened: saved-world'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Games scrolls from the margins around a centered lazy grid', (
    tester,
  ) async {
    await openPicker(
      tester,
      pickerFiles(extraModes: 200),
      const Size(1800, 800),
    );
    final tiles = find.byType(GameModeTile);
    expect(tester.getSize(find.byType(CustomScrollView)).width, 1800);
    expect(tester.getTopLeft(tiles.first).dx, 316);
    expect(tester.getTopRight(tiles.at(5)).dx, closeTo(1484, 0.01));
    expect(tiles.evaluate().length, lessThan(100));
    await tester.dragFrom(const Offset(40, 700), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Sandbox').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'player filters combine with variant search and survive opening a game',
    (tester) async {
      await openPicker(
        tester,
        pickerFiles(extraModes: 30),
        const Size(390, 844),
      );
      final chips = find.byType(ChoiceChip);
      expect(chips, findsNWidgets(6));
      Future<void> filter(int count) async {
        await tester.tap(chips.at(count));
        await tester.pumpAndSettle();
      }

      Iterable<String> labels() => tester
          .widgetList<GameModeTile>(find.byType(GameModeTile))
          .map((tile) => tile.label);
      await filter(1);
      expect(labels(), ['Bridge', 'Pairs', 'Poker']);
      await filter(2);
      expect(labels(), ['Bridge', 'Chess', 'Pairs', 'Poker']);
      await filter(5);
      expect(labels(), ['Pairs']);
      await tester.enterText(find.byType(SearchBar), 'hold em');
      await tester.pumpAndSettle();
      expect(labels(), isEmpty);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Sandbox'), findsOneWidget);
      await filter(3);
      await tester.enterText(find.byType(SearchBar), 'omaha');
      await tester.pumpAndSettle();
      expect(labels(), ['Poker']);
      await tester.tap(find.text('Poker'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(labels(), ['Poker']);
      expect(tester.widget<ChoiceChip>(chips.at(3)).selected, isTrue);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(labels(), ['Bridge', 'Pairs', 'Poker']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('small screens and large text keep filters and Play reachable', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openPicker(tester, pickerFiles(extraModes: 30), const Size(320, 740));
    await tester.tap(find.byType(ChoiceChip).last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Play Pairs'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play Pairs').hitTestable(), findsOneWidget);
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
      const description =
          'Our Friday table. We stopped before the next deal and will '
          'continue with the same players next week.';
      fileSystem.worldSystem.files.add(
        FileSystemFile(
          const AssetLocation(path: 'My table'),
          data: SetonixData.empty().setMetadata(
            const FileMetadata(name: 'My table', description: description),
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
      final preview = tester.widget<GameModeThumbnail>(
        find.byType(GameModeThumbnail),
      );
      expect(preview.sandbox, isTrue);
      expect(preview.mode, isNull);
      expect(find.text('My table'), findsWidgets);
      expect(tester.widget<Text>(find.text(description)).maxLines, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
