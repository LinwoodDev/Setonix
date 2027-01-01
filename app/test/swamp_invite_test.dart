import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/api/open.dart';
import 'package:setonix/api/swamp.dart';
import 'package:setonix/pages/game/multiplayer/swamp_token.dart';
import 'package:setonix/pages/home/connect.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:swamp_api/swamp_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final key = Uint8List.fromList(List.filled(32, 255));
  final invite = Uri.parse(
    'swamp+wss://example.org/relay?space=1#AQID:${encodeRoomCode(key)}',
  );

  test('shared direct addresses preserve explicit ports', () {
    for (final address in ['127.0.0.1:28006', 'https://example.org:443']) {
      final shared = getConnectUri(address).toString();
      expect(gameServerAddress(shared, true), gameServerAddress(address, true));
    }
  });

  test('raw and shared links preserve the Swamp scheme, port and key', () {
    for (final uri in [
      invite,
      getConnectUri(invite.toString()),
      getLaunchUri(
        path: '/connect',
        queryParameters: {'address': invite.toString()},
      ),
    ]) {
      final parsed = gameServerAddress(uri.toString(), false);
      expect(parsed, invite);
      expect(parsed.hasPort, isFalse);
      expect(decodeSwampInvite(parsed).key, key);
    }
    expect(
      gameServerAddress('127.0.0.1:28006', false),
      Uri.parse('ws://127.0.0.1:28006'),
    );
  });

  test(
    'Swamp access tokens are scoped by endpoint and role, not room',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final host = swampTokenStorage.host;
      final join = swampTokenStorage.join;
      final server = Uri.parse('example.org/relay?space=1');
      expect(
        await host.save(server, (value: 'host-token', remember: true)),
        isTrue,
      );
      expect(await host.read(invite.replace(port: 443)), 'host-token');
      expect(await join.read(invite), isNull);
      expect(
        await join.save(invite, (value: 'guest-token', remember: true)),
        isTrue,
      );
      expect(await join.read(invite.replace(fragment: 'other')), 'guest-token');
      for (final other in [
        invite.replace(host: 'elsewhere.org'),
        invite.replace(scheme: 'swamp+ws'),
        invite.replace(port: 8443),
        invite.replace(path: '/other'),
        invite.replace(query: 'space=2'),
      ]) {
        expect(await join.read(other), isNull);
      }
      expect(
        await join.save(invite, (value: 'guest-token', remember: false)),
        isTrue,
      );
      expect(await join.read(server), isNull);
      expect(await host.read(server), 'host-token');
    },
  );

  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: const [
      ...AppLocalizations.localizationsDelegates,
      LeapLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('joining requires a full invite, including in launch links', (
    tester,
  ) async {
    await tester.pumpWidget(app(const ConnectEditDialog()));
    for (final uri in [
      invite.removeFragment(),
      invite.replace(fragment: 'AQID:bad'),
      invite.replace(scheme: 'swamp+'),
    ]) {
      await tester.enterText(
        find.byType(TextFormField),
        getConnectUri(uri.toString()).toString(),
      );
      await tester.tap(find.bySubtype<FilledButton>());
      await tester.pumpAndSettle();
      expect(find.textContaining('room and key'), findsOneWidget);
    }
  });

  testWidgets('the invite fixes the secure switch to its relay protocol', (
    tester,
  ) async {
    await tester.pumpWidget(app(const ConnectEditDialog()));
    for (final secure in [false, true]) {
      final link = invite.replace(scheme: secure ? 'swamp+wss' : 'swamp+ws');
      await tester.enterText(
        find.byType(TextFormField),
        getConnectUri(link.toString()).toString(),
      );
      await tester.pumpAndSettle();
      final tile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Secure'),
      );
      expect(tile.value, secure);
      expect(tile.onChanged, isNull);
    }
  });

  testWidgets(
    'token prompt shows the relay, masks saved tokens and validates input',
    (tester) async {
      late Future<SwampAccessToken?> result;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => result = showSwampJoinTokenDialog(
                context,
                invite,
                savedToken: 'saved',
              ),
              child: const Text('Join'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Join'));
      await tester.pumpAndSettle();
      expect(find.text('wss://example.org/relay'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.obscureText, isTrue);
      expect(field.controller!.text, 'saved');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      await tester.enterText(find.byType(TextFormField), '');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'new');
      await tester.tap(find.byType(Checkbox));
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(await result, (value: 'new', remember: false));
    },
  );
}
