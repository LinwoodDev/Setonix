import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/api/swamp.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/pages/game/multiplayer/dialog.dart';
import 'package:setonix/services/network.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Host extends MultiplayerCubit {
  _Host(super.networkService);

  final attempts = <(Uri, String?)>[];
  late final result = Completer<void>();
  int? socketPort;

  @override
  Future<void> createSocket({GameProperty? property, int? port}) async {
    socketPort = port;
  }

  @override
  Future<void> createSwamp(Uri uri, {String? accessToken}) {
    attempts.add((uri, accessToken));
    return result.future;
  }
}

void main() {
  final server = Uri.parse('wss://swamp.example');
  late SettingsCubit settings;
  late _Host host;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'swamps': ['swamp.example'],
    });
    settings = SettingsCubit(await SharedPreferences.getInstance());
    final network = NetworkService(settings);
    host = _Host(network);
    addTearDown(settings.close);
    addTearDown(network.dispose);
    addTearDown(host.close);
    await swampTokenStorage.host.save(server, (value: 'saved', remember: true));
  });

  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: settings),
          BlocProvider<MultiplayerCubit>.value(value: host),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            LeapLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: StartMultiplayerDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a changed server never inherits a saved hosting token', (
    tester,
  ) async {
    await openDialog(tester);
    final address = find.byType(TextFormField).first;
    final token = find.byType(TextField).last;
    final remember = find.byType(Checkbox);
    expect(tester.widget<TextField>(token).obscureText, isTrue);
    expect(tester.widget<TextField>(token).controller!.text, 'saved');
    expect(tester.widget<Checkbox>(remember).value, isTrue);

    await tester.enterText(address, 'swamp.example#room');
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(host.attempts, isEmpty);
    expect(tester.widget<TextField>(token).controller!.text, isEmpty);
    expect(tester.widget<Checkbox>(remember).value, isFalse);

    final other = Uri.parse('wss://second.example');
    await tester.enterText(address, ' second.example ');
    await tester.enterText(token, 'new');
    await tester.tap(remember);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(host.attempts, [(other, 'new')]);
    expect(
      tester.widget<ElevatedButton>(find.bySubtype<ElevatedButton>()).enabled,
      isFalse,
    );
    expect(settings.state.swamps, ['swamp.example']);
    expect(await swampTokenStorage.host.read(other), isNull);

    host.result.complete();
    await tester.pumpAndSettle();
    expect(settings.state.swamps, ['second.example']);
    expect(await swampTokenStorage.host.read(other), 'new');
    expect(await swampTokenStorage.host.read(server), 'saved');
  });

  testWidgets('a failed room does not forget a saved token', (tester) async {
    await openDialog(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(host.attempts, [(server, 'saved')]);
    host.result.completeError(StateError('Room unavailable'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Room unavailable'), findsOneWidget);
    expect(await swampTokenStorage.host.read(server), 'saved');
  });

  testWidgets('hosting without a token can clear a saved token', (
    tester,
  ) async {
    await openDialog(tester);
    await tester.enterText(find.byType(TextFormField).last, '');
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(host.attempts, [(server, null)]);
    host.result.complete();
    await tester.pumpAndSettle();
    expect(await swampTokenStorage.host.read(server), isNull);
  });

  testWidgets('only direct WebSocket hosting is unavailable on web', (
    tester,
  ) async {
    await openDialog(tester);
    final start = find.bySubtype<ElevatedButton>();
    bool canStart() => tester.widget<ElevatedButton>(start).enabled;
    expect(canStart(), isTrue);
    await tester.enterText(find.byType(TextFormField).first, '');
    await tester.tap(find.text('Web Socket'));
    await tester.pumpAndSettle();
    expect(canStart(), !kIsWeb);
    if (!kIsWeb) {
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(host.socketPort, kDefaultPort);
    }
    await tester.tap(find.text('Swamp'));
    await tester.pumpAndSettle();
    expect(canStart(), isTrue);
  });
}
