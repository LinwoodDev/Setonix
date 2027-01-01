import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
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

void main() {
  testWidgets('a phone can add and reorder layers without changing the mode', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final mode = GameMode(
      script: 'example.luau',
      preview: 'cover.png',
      tables: const {'board': GameTable()},
      teams: {'red': GameTeam()},
    );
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
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('Markers');
    await tap('Add marker');
    await tester.enterText(find.byType(TextFormField).last, 'hint');
    await tap('Create');
    await tap('Save');
    await tap('hint');
    await tap('Add layer');
    await tester.tap(find.byType(DropdownMenu<MarkerType>));
    await tester.pumpAndSettle();
    await tap('Ring');
    await tap('Save');
    final up = find.byTooltip('Move layer up');
    await tester.ensureVisible(up);
    await tester.pumpAndSettle();
    await tester.tap(up);
    await tester.pumpAndSettle();
    expect(editor.state.getMode('test')!.toMap(), mode.toMap());
    await tap('Save');
    final result = editor.state.getMode('test')!;
    expect(result.markers.keys, ['hint']);
    expect(result.markers['hint']!.map((layer) => layer.type), [
      MarkerType.ring,
      MarkerType.dot,
    ]);
    expect(result.copyWith(markers: const {}).toMap(), mode.toMap());
  });
}
