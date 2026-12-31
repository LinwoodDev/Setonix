import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networker/networker.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/pages/game/multiplayer/players.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

class _Network extends Fake implements NetworkService {
  @override
  Future<void> sendServerInfo(LanProperty property) async {}

  @override
  void cancelServerInfo() {}

  @override
  Future<GameProperty> fetchRequiredInfo(Uri address) async =>
      const GameProperty(protocolVersions: kSetonixServerProtocolVersions);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  WorldBloc openWorld() {
    final world = WorldBloc(
      multiplayer: MultiplayerCubit(_Network()),
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      fileSystem: SetonixFileSystem(),
    );
    addTearDown(world.state.multiplayer.close);
    addTearDown(world.close);
    return world;
  }

  testWidgets('roster keeps the board usable and scrolls on small screens', (
    tester,
  ) async {
    final world = openWorld();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 420);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var close = false, multiplayer = false, board = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: BlocProvider.value(
          value: world,
          child: Scaffold(
            body: Stack(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => board = true,
                ),
                GamePlayersOverlay(
                  onClose: () => close = true,
                  onMultiplayer: () => multiplayer = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Players (1)'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    await tester.tapAt(const Offset(20, 380));
    expect(board, isTrue);

    world.add(
      ServerStateUpdated(
        ServerState(
          players: [
            const PlayerInfo(id: kAuthorityChannel, name: 'Sam'),
            const PlayerInfo(id: 2, name: '  '),
            for (var id = 3; id <= 24; id++)
              PlayerInfo(id: id, name: 'Guest $id'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Players (24)'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Player #2'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Guest 24'), 140);
    expect(find.text('Guest 24').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Multiplayer'));
    await tester.tap(find.byTooltip('Close'));
    expect(multiplayer && close, isTrue);
    expect(tester.takeException(), isNull);
  });

  test('host and clients receive joins, name changes and departures', () async {
    final world = openWorld();
    final host = world.state.multiplayer;
    await host.createSocket(port: 0);
    final server = host.state as MultiplayerConnectedState;
    final address = server.networker.address.replace(scheme: 'ws');
    final first = MultiplayerCubit(_Network()),
        second = MultiplayerCubit(_Network());
    addTearDown(first.close);
    addTearDown(second.close);

    Future<List<PlayerInfo>> roster(MultiplayerCubit session, int size) =>
        session.events
            .where((event) => event is ServerStateUpdated)
            .cast<ServerStateUpdated>()
            .map((event) => event.state.players)
            .firstWhere((players) => players.length == size)
            .timeout(const Duration(seconds: 5));

    final joined = roster(first, 2);
    await first.connectSocket(address);
    final players = await joined;
    expect(players.first.id, kAuthorityChannel);
    expect(players.last.name, 'Guest 1');
    final renamed = roster(first, 2);
    first.send(PlayerNameChangeRequest(players.last.id, 'Sam'));
    expect((await renamed).last.name, 'Sam');

    final lateJoin = roster(second, 3);
    final updated = roster(first, 3);
    await second.connectSocket(address);
    expect(await lateJoin, await updated);
    expect(world.state.world.serverState.players, await updated);
    final left = roster(first, 2);
    await second.disconnect();
    expect((await left).last.name, 'Sam');
    final cleared = roster(host, 0);
    await host.disconnect();
    expect(await cleared, isEmpty);
    expect(host.state, isA<MultiplayerDisabledState>());

    // The existing world must process the roster reset and resume local play.
    final resumed = world.stream
        .firstWhere((state) => state.messages.lastOrNull?.content == 'local')
        .timeout(const Duration(seconds: 5));
    await world.process(MessageRequest('local'));
    expect((await resumed).world.serverState.players, isEmpty);
  });
}
