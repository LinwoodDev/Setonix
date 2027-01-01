import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/editor.dart';
import 'package:setonix/pages/editor/mode_dialog.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

class _Files extends Fake
    implements SetonixFileSystem, TypedKeyFileSystem<SetonixData> {
  @override
  TypedKeyFileSystem<SetonixData> get editorSystem => this;

  @override
  Future<void> updateFile(String key, SetonixData data) async {}
}

Future<EditorCubit> _open(WidgetTester tester, GameMode mode) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 720);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final editor = EditorCubit(
    'pack',
    _Files(),
    SetonixData.empty().setMode('test', mode),
  );
  addTearDown(editor.close);
  await tester.pumpWidget(
    BlocProvider.value(
      value: editor,
      child: MaterialApp(
        localizationsDelegates: [
          ...AppLocalizations.localizationsDelegates,
          LeapLocalizations.delegate,
        ],
        home: const Scaffold(),
        initialRoute: '/edit',
        routes: {'/edit': (_) => const ModeEditorDialog(name: 'test')},
      ),
    ),
  );
  await tester.pumpAndSettle();
  return editor;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a phone keeps the player draft while editing other tabs', (
    tester,
  ) async {
    final mode = GameMode(
      script: 'example.luau',
      libraries: const ['shared.luau'],
      players: ModePlayers(min: 2, max: 4, recommended: 3),
      teams: {'red': GameTeam()},
    );
    final editor = await _open(tester, mode);
    for (final count in ['2', '4', '3']) {
      expect(find.text(count), findsOneWidget);
    }
    await _enter(tester, 'Maximum players', '6');
    await _enter(tester, 'Recommended players', '5');
    await _tap(tester, find.text('Markers'));
    await _tap(tester, find.text('General'));
    expect(find.text('6'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await _tap(tester, find.text('Teams'));
    await _tap(tester, find.byIcon(PhosphorIconsLight.trash));
    expect(editor.state.getMode('test')!.toMap(), mode.toMap());
    await _tap(tester, find.text('Save'));
    final expected = mode.copyWith(
      players: ModePlayers(min: 2, max: 6, recommended: 5),
      teams: const {},
    );
    expect(editor.state.getMode('test')!.toMap(), expected.toMap());
  });

  testWidgets('invalid counts block saving and the maximum is optional', (
    tester,
  ) async {
    final editor = await _open(tester, GameMode());
    final save = find.widgetWithText(ElevatedButton, 'Save');
    final loc = AppLocalizations.of(tester.element(save));
    void expectInvalid() {
      expect(find.text(loc.invalidPlayerRange), findsOneWidget);
      expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    }

    await _enter(tester, 'Maximum players', '5');
    expectInvalid();
    await _enter(tester, 'Minimum players', '0');
    expectInvalid();
    await _enter(tester, 'Minimum players', '6');
    expectInvalid();
    await _enter(tester, 'Minimum players', '2');
    await _enter(tester, 'Recommended players', '1');
    expectInvalid();
    await _enter(tester, 'Recommended players', '6');
    expectInvalid();
    await _tap(tester, find.text('Teams'));
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    await _tap(tester, find.text('General'));
    await _enter(tester, 'Maximum players', '4.5');
    expectInvalid();
    await _enter(tester, 'Maximum players', '');
    expect(find.text(loc.playersHint), findsOneWidget);
    await _tap(tester, save);
    final players = editor.state.getMode('test')!.players!;
    expect(players.min, 2);
    expect(players.max, isNull);
    expect(players.recommended, 6);
  });

  testWidgets('clearing all count fields removes the player metadata', (
    tester,
  ) async {
    final editor = await _open(
      tester,
      GameMode(players: ModePlayers(min: 1, max: 1, recommended: 1)),
    );
    await _enter(tester, 'Minimum players', '');
    await _enter(tester, 'Maximum players', '');
    await _enter(tester, 'Recommended players', '');
    await _tap(tester, find.text('Save'));
    expect(editor.state.getMode('test')!.players, isNull);
  });
}
