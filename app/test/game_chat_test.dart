import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/helpers/asset.dart';
import 'package:setonix/pages/game/chat.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

class _Multiplayer extends Fake implements MultiplayerCubit {}

class _Assets extends Fake implements GameAssetManager {}

class _World extends Bloc<PlayableWorldEvent, ClientWorldState>
    implements WorldBloc {
  _World(super.initialState);

  void receive(String content) {
    emit(
      state.copyWith(
        world: state.world.copyWith.messages.add(
          ChatMessage(author: 1, content: content, timestamp: DateTime(2026)),
        ),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

_World createWorld() => _World(
  ClientWorldState(
    multiplayer: _Multiplayer(),
    assetManager: _Assets(),
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
    world: WorldState(
      data: SetonixData.empty(),
      messages: List.generate(
        4,
        (i) => ChatMessage(
          author: 1,
          content: 'Message $i ' * 60,
          timestamp: DateTime(2026),
        ),
      ),
    ),
  ),
);
void main() {
  testWidgets('new previews pass taps through and expire after four seconds', (
    tester,
  ) async {
    final world = createWorld();
    addTearDown(world.close);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: BlocProvider<WorldBloc>.value(
            value: world,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                  ),
                ),
                GameChatOverlay(
                  open: false,
                  handVisible: false,
                  onClose: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final preview = find.textContaining('Hello', findRichText: true);
    world.receive('Hello');
    await tester.pumpAndSettle();
    expect(preview, findsOneWidget);
    await tester.tapAt(tester.getCenter(preview));
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 3));
    world.receive('Second');
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    final second = find.textContaining('Second', findRichText: true);
    await tester.pump(const Duration(seconds: 2));
    expect(second, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(second, findsNothing);
  });

  testWidgets(
    'closed chat hides messages and short screens keep input accessible',
    (tester) async {
      final world = createWorld();
      addTearDown(world.close);
      await tester.binding.setSurfaceSize(const Size(320, 180));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Widget chat(bool open) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: BlocProvider<WorldBloc>.value(
            value: world,
            child: GameChatOverlay(
              open: open,
              handVisible: true,
              onClose: () {},
            ),
          ),
        ),
      );
      final latest = find.textContaining('Message 3', findRichText: true);
      await tester.pumpWidget(chat(false));
      expect(latest, findsNothing);
      await tester.pumpWidget(chat(true));
      await tester.pump();
      expect(latest, findsOneWidget);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      // The visible hand occupies the bottom third of this viewport.
      expect(
        tester.getBottomLeft(find.byType(TextField)).dy,
        lessThanOrEqualTo(120),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(chat(false));
      expect(latest, findsNothing);
      expect(find.byType(TextField), findsNothing);
    },
  );
}
