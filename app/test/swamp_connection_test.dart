import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:networker/networker.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:swamp_api/swamp_api.dart';

class _Network extends Fake implements NetworkService {
  @override
  void cancelServerInfo() {}
}

MultiplayerCubit _peer() {
  final peer = MultiplayerCubit(_Network());
  addTearDown(peer.close);
  return peer;
}

// Forward the encrypted payload unchanged, replacing the destination channel
// with the sender's channel as a two-player Swamp room would.
class _Room {
  static const token = 'test-access-token';
  final roomId = Uint8List.fromList([1, 2, 3]);
  final commands = <SwampCommand>[];
  final peers = <int, WebSocket>{};
  bool requireHostToken = false;
  bool requireJoinToken = false;

  Future<Uri> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen(_handle);
    return Uri(
      scheme: 'swamp+ws',
      host: server.address.address,
      port: server.port,
    );
  }

  Future<void> _handle(HttpRequest request) async {
    expect(request.uri.toString(), isNot(contains(token)));
    expect(request.uri.hasFragment, isFalse);
    final socket = await WebSocketTransformer.upgrade(
      request,
      protocolSelector: (_) => swampSubprotocol(),
    );
    const config = RpcConfig(channelField: false);
    void send(WebSocket to, SwampEvent event, Uint8List data) => to.add(
      RpcNetworkerPacket.named(name: event, data: data).toBytes(config),
    );

    var authenticated = false;
    late int channel;
    await for (final message in socket) {
      final packet = RpcNetworkerPacket.fromBytes(
        config,
        Uint8List.fromList(message as List<int>),
      );
      final command = SwampCommand.values[packet.function];
      commands.add(command);
      switch (command) {
        case SwampCommand.authenticate:
          authenticated = utf8.decode(packet.data) == token;
          if (!authenticated) {
            send(socket, SwampEvent.authenticationFailed, Uint8List(0));
            await socket.close();
            return;
          }
          send(socket, SwampEvent.authenticated, Uint8List(0));
        case SwampCommand.createRoom:
        case SwampCommand.joinRoom:
          final hosting = command == SwampCommand.createRoom;
          if (hosting && requireHostToken && !authenticated) {
            send(
              socket,
              SwampEvent.roomCreationFailed,
              Uint8List.fromList([CreationFailedReason.unauthorized.value]),
            );
            continue;
          }
          if (!hosting && requireJoinToken && !authenticated) {
            send(socket, SwampEvent.authenticationFailed, Uint8List(0));
            await socket.close();
            return;
          }
          if (!hosting) expect(packet.data, roomId);
          channel = hosting ? kAuthorityChannel : 2;
          peers[channel] = socket;
          final info = RoomInfo(
            flags: 0,
            maxPlayers: 2,
            currentId: channel,
            roomId: roomId,
          );
          send(socket, SwampEvent.roomInfo, info.toBytes());
          if (!hosting) {
            send(
              peers[kAuthorityChannel]!,
              SwampEvent.playerJoined,
              Uint8List.fromList([0, channel]),
            );
          }
        case SwampCommand.message:
          final other = channel == kAuthorityChannel ? 2 : kAuthorityChannel;
          expect(packet.data.sublist(0, 2), [0, other]);
          expect(
            latin1.decode(packet.data),
            isNot(contains('private message')),
          );
          packet.data[1] = channel;
          send(peers[other]!, SwampEvent.message, packet.data);
        default:
          fail('Unexpected Swamp command: $command');
      }
    }
  }
}

void main() {
  test('Swamp requires an invite to join and a bare server to host', () async {
    final room = _Room();
    final server = await room.start();
    final peer = _peer();
    final invite = server.replace(
      fragment:
          '${encodeRoomCode(room.roomId)}:${encodeRoomCode(Uint8List(32))}',
    );
    await expectLater(peer.createSwamp(invite), throwsFormatException);
    expect(peer.state, isA<MultiplayerDisabledState>());
    await peer.connect(server);
    expect(
      (peer.state as MultiplayerDisconnectedState).error,
      isA<FormatException>(),
    );
    expect(room.commands, isEmpty);
  });

  test('Swamp authentication errors allow retrying with a token', () async {
    final room = _Room()
      ..requireHostToken = true
      ..requireJoinToken = true;
    final address = await room.start();
    final host = _peer();
    await expectLater(host.createSwamp(address), throwsStateError);
    expect(host.state, isA<MultiplayerDisabledState>());
    await host.createSwamp(address, accessToken: _Room.token);
    final invite = await (host.state as MultiplayerConnectedState)
        .getShareAddress();
    expect(invite.scheme, 'swamp+ws');
    expect(invite.toString(), isNot(contains(_Room.token)));

    final client = _peer();
    await client.connect(invite);
    expect(
      (client.state as MultiplayerDisconnectedState).error,
      isA<SwampAuthenticationException>(),
    );
    await client.connectSwamp(invite, accessToken: 'invalid');
    expect(
      (client.state as MultiplayerDisconnectedState).error,
      isA<SwampAuthenticationException>(),
    );
    await client.connectSwamp(invite, accessToken: _Room.token);
    expect(client.isConnected, isTrue);
    await client.disconnect();
    room.requireJoinToken = false;
    await client.reconnect();
    expect(client.isConnected, isTrue);
    expect(room.commands, [
      SwampCommand.createRoom,
      SwampCommand.authenticate,
      SwampCommand.createRoom,
      SwampCommand.joinRoom,
      SwampCommand.authenticate,
      SwampCommand.authenticate,
      SwampCommand.joinRoom,
      SwampCommand.joinRoom,
    ]);
  });

  test(
    'only a rejected guest prompts for a token, including on reconnect',
    () async {
      final room = _Room();
      final address = await room.start();
      final host = _peer();
      await host.createSwamp(address);
      final invite = await (host.state as MultiplayerConnectedState)
          .getShareAddress();
      var prompts = 0;
      final client = MultiplayerCubit(
        _Network(),
        onSwampGuestRejected: (cubit, uri) async {
          expect(cubit.state, isA<MultiplayerConnectingState>());
          expect(uri, invite);
          prompts++;
          await cubit.connectSwamp(
            uri,
            accessToken: prompts == 1 ? 'invalid' : _Room.token,
          );
        },
      );
      addTearDown(client.close);
      await client.connect(invite);
      expect(prompts, 0);
      await client.disconnect();

      room.requireJoinToken = true;
      await client.reconnect();
      expect(prompts, 1);
      expect(
        (client.state as MultiplayerDisconnectedState).error,
        isA<SwampAuthenticationException>(),
      );
      await client.reconnect();
      expect(prompts, 2);
      expect(client.isConnected, isTrue);
    },
  );

  test('Swamp host and guest exchange encrypted game events', () async {
    final room = _Room();
    final address = await room.start();
    final host = _peer();
    await host.createSwamp(address, accessToken: '');
    expect(host.isServer, isTrue);
    expect(host.isClient, isFalse);
    final state = host.state as MultiplayerConnectedState;
    expect((state.networker as SwampConnection).server.hasFragment, isFalse);
    expect(state.serverIdentity, isNotNull);
    final joined = host.inits.first;
    final guest = _peer();
    await guest.connect(await state.getShareAddress());
    expect(guest.isClient, isTrue);
    expect(guest.isServer, isFalse);
    final guestState = guest.state as MultiplayerConnectedState;
    expect(
      (guestState.networker as SwampConnection).server.hasFragment,
      isFalse,
    );
    expect(guestState.serverIdentity, state.serverIdentity);
    expect((await joined.timeout(kTimeoutDelay)).$1, 2);
    expect(room.commands, [SwampCommand.createRoom, SwampCommand.joinRoom]);

    // Swamp membership alone must not grant access to the Setonix world.
    final firstEvent = guest.events.first;
    host.sendServer(WorldInitialized(info: const GameInfo()));
    host.sendServer(WorldInitialized(info: const GameInfo()), 2);
    final challenge = state.challengeManager!.generateNewChallenge(2);
    host.sendServer(
      AuthenticatedRequested(
        challenge: challenge.nonce,
        serverId: challenge.serverId,
        channel: challenge.channel,
        issuedAt: challenge.issuedAt,
        expiresAt: challenge.expiresAt,
      ),
      2,
    );
    expect(
      await firstEvent.timeout(kTimeoutDelay),
      isA<AuthenticatedRequested>(),
    );
    expect(room.commands.where((c) => c == SwampCommand.message), hasLength(1));
    await state.userManager.addUser(2);
    host.completeAuthentication(2);

    final request = host.serverEvents.first;
    guest.send(MessageRequest('private message'));
    final packet = await request.timeout(kTimeoutDelay);
    expect(packet.channel, 2);
    expect((packet.data as MessageRequest).message, 'private message');

    final reply = guest.events.firstWhere((e) => e is MessageSent);
    host.sendServer(MessageSent(2, 'private message received'));
    expect(
      (await reply.timeout(kTimeoutDelay) as MessageSent).message,
      'private message received',
    );
  });
}
