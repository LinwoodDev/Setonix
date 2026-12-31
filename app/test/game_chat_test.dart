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

class _Multiplayer extends Fake implements MultiplayerCubit {
  @override
  final state = MultiplayerDisabledState();
}

class _Assets extends Fake implements GameAssetManager {}

class _World extends Bloc<PlayableWorldEvent, ClientWorldState>
    implements WorldBloc {
  _World(super.initialState);

  final sent = <String>[];

  @override
  Future<void> process(WorldEvent event) async {
    sent.add((event as MessageRequest).message);
  }

  void receive(String content, {int author = 2}) {
    emit(
      state.copyWith(
        world: state.world.copyWith.messages.add(
          ChatMessage(
            author: author,
            content: content,
            timestamp: DateTime(2026, 1, 1, 15, 42),
          ),
        ),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

_World createWorld({int count = 4}) => _World(
  ClientWorldState(
    multiplayer: _Multiplayer(),
    assetManager: _Assets(),
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
    world: WorldState(
      data: SetonixData.empty(),
      serverState: const ServerState(players: [PlayerInfo(id: 2, name: 'Sam')]),
      messages: List.generate(
        count,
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
  Widget gameChat(_World world) {
    var open = false;
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: BlocProvider<WorldBloc>.value(
        value: world,
        child: StatefulBuilder(
          builder: (_, setState) {
            void toggle() => setState(() => open = !open);
            return Scaffold(
              appBar: AppBar(
                actions: [GameChatButton(open: open, onPressed: toggle)],
              ),
              body: GameChatOverlay(
                open: open,
                handVisible: false,
                onClose: toggle,
              ),
            );
          },
        ),
      ),
    );
  }

  testWidgets('chat sends nonempty messages by button or keyboard', (
    tester,
  ) async {
    final world = createWorld(count: 0);
    addTearDown(world.close);
    await tester.pumpWidget(gameChat(world));
    await tester.tap(find.byType(GameChatButton));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final send = find.byTooltip('Send message');
    await tester.enterText(field, '  ');
    await tester.pump();
    await tester.tap(send);
    expect(world.sent, isEmpty);
    await tester.enterText(field, '  Hello  ');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(world.sent, ['Hello']);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.enterText(field, 'Your turn');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(world.sent, ['Hello', 'Your turn']);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets(
    'round results stay together and the unread count clears when opened',
    (tester) async {
      final world = createWorld(count: 0);
      addTearDown(world.close);
      await tester.pumpWidget(gameChat(world));
      world.receive('Sam wins', author: 0);
      world.receive('Jo draws', author: 0);
      world.receive('Round complete', author: 0);
      await tester.pump();
      expect(
        find.textContaining('Game: Sam wins', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Jo draws', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('Round complete', findRichText: true),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 4));
      expect(
        find.textContaining('Round complete', findRichText: true),
        findsNothing,
      );
      expect(find.text('3'), findsOneWidget);
      await tester.tap(find.byType(GameChatButton));
      await tester.pumpAndSettle();
      expect(find.text('3'), findsNothing);
      expect(find.text('Round complete'), findsOneWidget);
      expect(find.text('Player #0'), findsNothing);
      await tester.tap(find.byType(GameChatButton));
      await tester.pumpAndSettle();
      world.receive('My reply', author: 1);
      await tester.pump();
      expect(find.text('1'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'chat shows names, local times, and scrolls back beyond four messages',
    (tester) async {
      final world = createWorld(count: 0);
      addTearDown(world.close);
      world.receive('First');
      for (var i = 0; i < 10; i++) {
        world.receive('Move $i');
      }
      world.receive('A guest joined', author: 8);
      world.receive('Your turn');
      world.receive('Thanks!', author: 1);
      await tester.pumpWidget(gameChat(world));
      expect(find.text('14'), findsNothing);
      await tester.tap(find.byType(GameChatButton));
      await tester.pumpAndSettle();
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Player #8'), findsOneWidget);
      expect(find.text('Sam'), findsWidgets);
      final clock = const TimeOfDay(
        hour: 15,
        minute: 42,
      ).format(tester.element(find.byType(GameChatOverlay)));
      expect(find.text(clock), findsWidgets);
      expect(
        tester.getCenter(find.text('Thanks!')).dx,
        greaterThan(tester.getCenter(find.text('Your turn')).dx),
      );
      await tester.drag(find.byType(ListView), const Offset(0, 1200));
      await tester.pumpAndSettle();
      expect(find.text('First').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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
