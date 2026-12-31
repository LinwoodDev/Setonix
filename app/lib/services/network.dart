import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:setonix/api/open.dart';
import 'package:swamp_api/swamp_api.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:rxdart/rxdart.dart';

const kTimeoutDelay = Duration(seconds: 5);
const kBroadcastDelay = Duration(seconds: 1);

class NetworkService {
  final SettingsCubit settingsCubit;
  RawDatagramSocket? _server;
  StreamSubscription<List<(GameServer, LanProperty?)>>? _discoverySubscription;

  final BehaviorSubject<List<(GameServer, LanProperty?)>> _servers =
      BehaviorSubject.seeded([]);

  NetworkService(this.settingsCubit);

  Future<void> init({RawDatagramSocket? discoverySocket}) async {
    if (!kIsWeb) {
      try {
        _server =
            discoverySocket ??
            await RawDatagramSocket.bind(
              InternetAddress.anyIPv4,
              kBroadcastPort,
            );
        _server!.broadcastEnabled = true;
      } catch (_) {}
    }
    _discoverySubscription = _fetchServers().listen((event) {
      _servers.add(event);
    });
  }

  void dispose() {
    cancelServerInfo();
    _server?.close();
    unawaited(_discoverySubscription?.cancel());
    unawaited(_servers.close());
  }

  Stream<List<(GameServer, LanProperty?)>> _fetchServers() async* {
    final networkedServers = <LanGameServer, (DateTime, LanProperty)>{};
    List<(GameServer, LanProperty?)> buildServers() => [
      ...settingsCubit.state.servers.map((server) => (server, null)),
      ...networkedServers.entries.map((entry) => (entry.key, entry.value.$2)),
    ];

    yield buildServers();
    final settingsStream = settingsCubit.stream.map((event) => buildServers());
    final socket = _server;
    if (socket == null) {
      yield* settingsStream;
      return;
    }

    final serverStream = socket
        .where((event) => event == RawSocketEvent.read)
        .map((_) {
          var changed = false;
          for (
            var datagram = socket.receive();
            datagram != null;
            datagram = socket.receive()
          ) {
            try {
              final property = LanPropertyMapper.fromJson(
                _decodeAnnouncement(datagram.data),
              );
              if (property.port < 1 || property.port > 65535) continue;
              final server = LanGameServer(
                address: '${datagram.address.address}:${property.port}',
                secure: false,
              );
              changed |= networkedServers[server]?.$2 != property;
              networkedServers[server] = (DateTime.now(), property);
            } catch (_) {
              // Ignore unrelated or invalid UDP messages.
            }
          }
          return changed;
        })
        .where((changed) => changed)
        .map((_) => buildServers());
    final expirationStream = Stream.periodic(kBroadcastDelay)
        .where((_) {
          final count = networkedServers.length;
          final cutoff = DateTime.now().subtract(kTimeoutDelay);
          networkedServers.removeWhere((_, entry) => !entry.$1.isAfter(cutoff));
          return networkedServers.length != count;
        })
        .map((_) => buildServers());
    yield* Rx.merge([serverStream, expirationStream, settingsStream]);
  }

  String _decodeAnnouncement(Uint8List data) {
    try {
      return utf8.decode(data);
    } on FormatException {
      // Older senders wrote character code units directly into the datagram.
      return latin1.decode(data);
    }
  }

  (Timer, RawDatagramSocket)? _broadcast;

  Future<void> sendServerInfo(LanProperty property) async {
    if (kIsWeb) return;
    cancelServerInfo();
    final data = utf8.encode(property.toJson());
    final destination = InternetAddress('255.255.255.255');
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    _broadcast = (
      Timer.periodic(kBroadcastDelay, (_) {
        socket.send(data, destination, kBroadcastPort);
      }),
      socket,
    );
  }

  void cancelServerInfo() {
    _broadcast?.$1.cancel();
    _broadcast?.$2.close();
    _broadcast = null;
  }

  Uri _httpAddress(Uri address) => switch (address.scheme) {
    'ws' => address.replace(scheme: 'http'),
    'wss' => address.replace(scheme: 'https'),
    _ => address,
  };

  Future<GameProperty> fetchRequiredInfo(Uri address) async {
    address = _httpAddress(address);
    final response = await http.get(
      address,
      headers: {
        HttpHeaders.contentTypeHeader: 'application/json',
        'X-Setonix-Method': kInfoMethod,
      },
    );
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Server information request failed with status '
        '${response.statusCode}.',
        uri: address,
      );
    }
    return GamePropertyMapper.fromJson(response.body);
  }

  Future<GameProperty?> fetchInfo(Uri address) async {
    if (isSwampAddress(address)) return null;
    try {
      return await fetchRequiredInfo(address);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> fetchThumbnail(GameServer server) async {
    if (server is ListGameServer && server.thumbnail.isNotEmpty) {
      return fetchThumbnailUrl(Uri.parse(server.thumbnail));
    }
    try {
      final client = http.Client();
      try {
        final request = http.Request(
          'GET',
          buildServerAddress(
            Uri.parse(server.address),
            server.secure,
            webSockets: false,
          ),
        )..headers['X-Setonix-Method'] = kThumbnailMethod;
        final response = await client.send(request);
        if (response.statusCode != HttpStatus.ok) return null;
        final contentType = response.headers[HttpHeaders.contentTypeHeader]
            ?.split(';')
            .first;
        if (!kAllowedThumbnailContentTypes.contains(contentType)) return null;
        final contentLength = response.contentLength;
        if (contentLength != null && contentLength > kMaxThumbnailSize) {
          return null;
        }
        final builder = BytesBuilder(copy: false);
        var length = 0;
        await for (final chunk in response.stream) {
          length += chunk.length;
          if (length > kMaxThumbnailSize) return null;
          builder.add(chunk);
        }
        return builder.takeBytes();
      } finally {
        client.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> fetchThumbnailUrl(Uri uri) async {
    try {
      final client = http.Client();
      try {
        final request = http.Request('GET', uri);
        final response = await client.send(request);
        if (response.statusCode != HttpStatus.ok) return null;
        final contentType = response.headers[HttpHeaders.contentTypeHeader]
            ?.split(';')
            .first;
        if (!kAllowedThumbnailContentTypes.contains(contentType)) return null;
        final contentLength = response.contentLength;
        if (contentLength != null && contentLength > kMaxThumbnailSize) {
          return null;
        }
        final builder = BytesBuilder(copy: false);
        var length = 0;
        await for (final chunk in response.stream) {
          length += chunk.length;
          if (length > kMaxThumbnailSize) return null;
          builder.add(chunk);
        }
        return builder.takeBytes();
      } finally {
        client.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<GameProperty?> _fetchServer(
    GameServer server,
    LanProperty? property, {
    Map<GameServer, Future<GameProperty?>> cached = const {},
  }) async {
    property ??= const LanProperty();
    return cached[server] ??
        switch (server) {
          LanGameServer() => Future.value(property),
          ListGameServer() => cached[server] = fetchInfo(
            gameServerAddress(server.address, server.secure, webSockets: false),
          ).onError((_, _) => null),
        };
  }

  Stream<Map<GameServer, GameProperty?>> _fetchBrowsableServersWithProperties({
    Map<GameServer, Future<GameProperty?>>? cached,
    required Map<GameServer, GameProperty?> returned,
  }) {
    final lists = settingsCubit.state.serverList;
    Future<List<GameServer>> fetchList(String address) async {
      try {
        final response = await http.get(
          Uri.parse(address),
          headers: {HttpHeaders.contentTypeHeader: 'application/json'},
        );
        if (response.statusCode != HttpStatus.ok) return [];
        final result = jsonDecode(response.body);
        if (result is! Map || result['servers'] is! List) return [];
        final servers = <GameServer>[];
        for (final entry in result['servers'] as List) {
          if (entry is! Map<String, dynamic>) continue;
          try {
            servers.add(BrowsedGameServerMapper.fromMap(entry));
          } catch (_) {
            // Keep the other entries if one server is malformed.
          }
        }
        return servers;
      } catch (_) {
        return [];
      }
    }

    final currentCached = cached ?? <GameServer, Future<GameProperty?>>{};
    Stream<Map<GameServer, GameProperty?>> fetchServers(String address) async* {
      final servers = await fetchList(address);
      for (final server in servers) {
        returned.putIfAbsent(server, () => const GameProperty());
      }
      yield Map.unmodifiable(returned);
      for (final server in servers) {
        try {
          returned[server] = await _fetchServer(
            server,
            null,
            cached: currentCached,
          );
        } catch (_) {
          returned[server] = null;
        }
        yield Map.unmodifiable(returned);
      }
    }

    final streams = lists.map((e) => fetchServers(e));
    return Rx.merge(streams);
  }

  Stream<Map<GameServer, GameProperty?>> fetchServersWithProperties({
    bool browsable = true,
    bool local = true,
  }) async* {
    Map<GameServer, Future<GameProperty?>> cached = {};
    final returned = <GameServer, GameProperty?>{};
    yield const {};
    Stream<Map<GameServer, GameProperty?>> fetchLocal() async* {
      await for (final event in _servers) {
        returned.removeWhere(
          (key, value) =>
              key is! BrowsedGameServer && !event.any((e) => e.$1 == key),
        );
        for (final (server, _) in event) {
          returned.putIfAbsent(server, () => const GameProperty());
        }
        yield Map.unmodifiable(returned);

        if (event.isEmpty) {
          continue;
        }

        for (final e in event) {
          try {
            returned[e.$1] = await _fetchServer(e.$1, e.$2, cached: cached);
          } catch (_) {
            returned[e.$1] = null;
          }
          yield Map.unmodifiable(returned);
        }
      }
    }

    if (browsable) {
      if (!local) {
        yield* _fetchBrowsableServersWithProperties(
          cached: cached,
          returned: returned,
        );
      } else {
        yield* Rx.merge([
          fetchLocal(),
          _fetchBrowsableServersWithProperties(
            cached: cached,
            returned: returned,
          ),
        ]);
      }
    } else if (local) {
      yield* fetchLocal();
    }
  }
}
