import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Network extends NetworkService {
  _Network(super.settingsCubit);

  @override
  Future<GameProperty?> fetchInfo(Uri address) async => const GameProperty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('directory status and thumbnails contact the listed host', () async {
    final server = BrowsedGameServer(address: 'play.example.org');
    final list = Uri.parse('https://lists.example.org/servers.json');
    SharedPreferences.setMockInitialValues({
      'serverList': [list.toString()],
    });
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = NetworkService(settings);
    addTearDown(() async {
      network.dispose();
      await settings.close();
    });
    final requests = <(Uri, String?)>[];
    await http.runWithClient(
      () async {
        final servers = await network
            .fetchServersWithProperties(local: false)
            .last;
        expect(servers[server]?.description, 'Ready');
        expect(
          await network.fetchThumbnail(server),
          MockClient.pngResponse().bodyBytes,
        );
      },
      () => MockClient((request) async {
        if (request.url == list) {
          return http.Response(
            jsonEncode({
              'servers': [server.toMap()],
            }),
            200,
          );
        }
        final method = request.headers['X-Setonix-Method'];
        expect(request.headers, isNot(contains(HttpHeaders.contentTypeHeader)));
        requests.add((request.url, method));
        if (method == kThumbnailMethod) return MockClient.pngResponse();
        return http.Response(
          const GameProperty(description: 'Ready').toJson(),
          200,
        );
      }),
    );
    final target = Uri.parse('https://play.example.org:$kDefaultPort');
    expect(requests, [(target, kInfoMethod), (target, kThumbnailMethod)]);
  });

  test('LAN servers on one host survive settings changes and expire', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = _Network(settings);
    final sender = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() async {
      sender.close();
      network.dispose();
      await settings.close();
    });
    // Keep test announcements private even if Setonix is already running.
    final receiver = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    await network.init(discoverySocket: receiver);

    final first = LanGameServer(address: '127.0.0.1:28101', secure: false);
    final second = LanGameServer(address: '127.0.0.1:28102', secure: false);
    final saved = ListGameServer(address: 'saved.example.com');
    final updates = network.fetchServersWithProperties(browsable: false);

    final discovered = updates
        .firstWhere((servers) => servers[second]?.description == 'Second')
        .timeout(const Duration(seconds: 2));
    for (final port in [28101, 28102]) {
      final property = LanProperty(
        port: port,
        description: port == 28101 ? 'Café 🎲' : 'Second',
        currentPlayers: 2,
      );
      sender.send(
        utf8.encode(property.toJson()),
        InternetAddress.loopbackIPv4,
        receiver.port,
      );
    }
    final found = await discovered;
    expect(found[first]?.description, 'Café 🎲');
    expect(found[first]?.currentPlayers, 2);

    final settingsChanged = network
        .fetchServersWithProperties(browsable: false)
        .firstWhere((servers) => servers.containsKey(saved));
    await settings.addServer(saved);
    expect((await settingsChanged).keys, containsAll([first, second, saved]));

    final expired = await network
        .fetchServersWithProperties(browsable: false)
        .firstWhere(
          (servers) => servers.length == 1 && servers.containsKey(saved),
        )
        .timeout(kTimeoutDelay + const Duration(seconds: 2));
    expect(expired.keys, [saved]);
    expect(found.keys, containsAll([first, second]));
  });

  test('a bad directory entry does not hide the valid entries', () async {
    final public = BrowsedGameServer(address: 'public.example.com');
    SharedPreferences.setMockInitialValues({
      'serverList': ['https://lists.example.com/servers.json'],
    });
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = _Network(settings);
    addTearDown(() async {
      network.dispose();
      await settings.close();
    });

    final result = await http.runWithClient(
      () => network.fetchServersWithProperties(local: false).toList(),
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'servers': [42, public.toMap()],
          }),
          200,
        ),
      ),
    );
    expect(result.first, isEmpty);
    expect(result.last.keys, [public]);
  });

  test('local settings changes preserve public server listings', () async {
    final original = ListGameServer(address: 'original.example.com');
    final added = ListGameServer(address: 'added.example.com');
    final public = BrowsedGameServer(address: 'public.example.com');
    SharedPreferences.setMockInitialValues({
      'servers': [original.toJson()],
      'serverList': ['https://lists.example.com/servers.json'],
    });
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = _Network(settings);
    StreamSubscription<Map<GameServer, GameProperty?>>? subscription;
    addTearDown(() async {
      network.dispose();
      await subscription?.cancel();
      await settings.close();
    });

    await http.runWithClient(
      () async {
        await network.init();
        final publicLoaded = Completer<void>();
        final localAdded = Completer<Map<GameServer, GameProperty?>>();
        final localRemoved = Completer<Map<GameServer, GameProperty?>>();
        subscription = network.fetchServersWithProperties().listen((servers) {
          final snapshot = Map<GameServer, GameProperty?>.of(servers);
          if (snapshot.containsKey(public) && !publicLoaded.isCompleted) {
            publicLoaded.complete();
          }
          if (snapshot.containsKey(added) && !localAdded.isCompleted) {
            localAdded.complete(snapshot);
          }
          if (localAdded.isCompleted &&
              !snapshot.containsKey(original) &&
              !localRemoved.isCompleted) {
            localRemoved.complete(snapshot);
          }
        });
        await publicLoaded.future.timeout(const Duration(seconds: 5));
        await settings.addServer(added);
        final afterAdd = await localAdded.future.timeout(
          const Duration(seconds: 5),
        );
        expect(afterAdd.keys, containsAll([original, added, public]));
        await settings.removeServer(0);
        final afterRemove = await localRemoved.future.timeout(
          const Duration(seconds: 5),
        );
        expect(afterRemove.keys, containsAll([added, public]));
        expect(afterRemove.keys, isNot(contains(original)));
      },
      () => MockClient((request) async {
        expect(request.url.host, 'lists.example.com');
        return http.Response(
          jsonEncode({
            'servers': [public.toMap()],
          }),
          200,
        );
      }),
    );
  });
}
