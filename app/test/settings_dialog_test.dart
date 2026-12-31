import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/api/settings.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> openDialog(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsCubit(await SharedPreferences.getInstance());
    addTearDown(settings.close);

    await tester.pumpWidget(
      BlocProvider.value(
        value: settings,
        child: MaterialApp(
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            LeapLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openSettings(context),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsLeapDialogNavigator), findsOneWidget);
    expect(find.byType(SettingsLeapView<SetonixSettings>), findsOneWidget);
  }

  testWidgets('desktop settings render independently of the backdrop blur', (
    tester,
  ) async {
    await openDialog(tester, const Size(1876, 968));
    expect(
      find.ancestor(
        of: find.byType(SettingsLeapView<SetonixSettings>),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Inputs'));
    await tester.pumpAndSettle();
    expect(find.text('Sensitivity'), findsOneWidget);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsLeapView<SetonixSettings>), findsNothing);
  });

  testWidgets('a search result opens the setting and saves changes', (
    tester,
  ) async {
    await openDialog(tester, const Size(400, 800));
    await tester.enterText(find.byType(SearchBar), 'stacked');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stacked cards'));
    await tester.pumpAndSettle();
    expect(
      find.byType(SettingsLeapGeneratedPage<SetonixSettings>),
      findsOneWidget,
    );
    final prefs = await SharedPreferences.getInstance();
    final previous = tester
        .element(find.text('Stacked cards'))
        .read<SettingsCubit>()
        .state
        .stackedCards;
    await tester.ensureVisible(find.text('Stacked cards'));
    await tester.tap(find.text('Stacked cards'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('stackedCards'), !previous);
  });

  testWidgets('narrow settings navigate back inside the dialog', (
    tester,
  ) async {
    await openDialog(tester, const Size(400, 800));
    await tester.tap(find.text('Inputs'));
    await tester.pumpAndSettle();
    expect(find.text('Sensitivity'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Server lists'));
    await tester.pumpAndSettle();
    expect(find.text('Add server list'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Open settings'), findsOneWidget);
  });
}
