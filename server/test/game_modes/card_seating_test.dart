import 'dart:io';

import 'package:setonix_api/setonix_api.dart';
import 'package:setonix_plugin/setonix_plugin.dart';
import 'package:test/test.dart';

import '../support/card_game.dart';
import '../support/script_game.dart';

Iterable<String> _actions(ScriptGame game, int player) =>
    game.toolbars[player]!.actions.map((action) => action.id);

Future<void> _answer(ScriptGame game, String choice, {int player = 1}) async {
  final dialog = game.state.dialogs.single;
  await game.event(
    DialogCloseRequest(dialog.id, GameDialogValue(const {}, choice)),
    player,
  );
}

void _expectHidden(ScriptGame game, String message) {
  expect(game.round['turn'], isNull);
  for (final player in game.players) {
    final hints = game.toolbars[player]!.boardHints!;
    expect(hints.view, isNull);
    expect(hints.moves, isEmpty);
    expect(game.noteFor(player), contains(message));
    expect(game.noteFor(player), isNot(contains('Your seat')));
  }
  final cards = game.sharedState.table.cells.values.expand(
    (cell) => cell.objects,
  );
  expect(cards, isNotEmpty);
  for (final card in cards) {
    expect(card.hidden, isTrue);
    expect(card.variation, isNull);
  }
}

void main() {
  setUpAll(initPluginSystem);
  tearDownAll(disposePluginSystem);

  test('a reused channel cannot inherit a hand after a missed leave', () async {
    final game = await cardGame('whist', ids: [1, 2]);
    addTearDown(game.dispose);
    expect(game.toolbars[2]!.boardHints!.view, isNotNull);
    game.players.remove(2);
    game.toolbars.remove(2);
    game.notes.remove(2);
    await game.join(2);
    _expectHidden(game, 'A player left');
  });

  test('only the host can choose players, even during another turn', () async {
    final game = await cardGame('whist', ids: [1, 2]);
    addTearDown(game.dispose);
    await game.tap(0, 3);
    final original = game.round;
    expect(original['turn'], 2);
    expect(_actions(game, 1), containsAll(['players', 'new_deal']));
    expect(_actions(game, 2), isEmpty);
    await game.action(2, 'players');
    await game.action(2, 'new_deal');
    expect(game.state.dialogs, isEmpty);
    expect(game.round, original);

    await game.action(1, 'players');
    final id = game.state.dialogs.single.id;
    await _answer(game, 'bots_0', player: 2);
    expect(game.state.dialogs.single.id, id);
    expect(game.round, original);
    await _answer(game, '');
    expect(game.state.dialogs, isEmpty);
    expect(game.round, original);
    expect(game.toolbars[2]!.boardHints!.moves, isNotEmpty);
  });

  test('Whist waits for four people without exposing any hand', () async {
    final game = await cardGame('whist', ids: [1, 2]);
    addTearDown(game.dispose);
    await game.action(1, 'players');
    await _answer(game, 'bots_0');
    expect(game.round['bots'], 0);
    expect(game.round['humans'], 4);
    final waiting = game.cards;
    _expectHidden(game, 'Waiting for 2 more');
    await game.tap(0, 3);
    await game.join(3);
    _expectHidden(game, 'Waiting for 1 more');
    // A seat can still be filled again while no one has seen their cards.
    await game.leave(3);
    await game.join(3);
    await game.join(4);
    expect(game.round['turn'], 1);
    expect(game.cards, waiting);
    final hands = (waiting['hands'] as List).cast<List>();
    for (final id in game.players) {
      final hand = game
          .tableFor(id)
          .cells
          .entries
          .where((entry) => entry.key.y >= 3)
          .map((entry) => entry.value.objects.single.variation);
      expect(hand, unorderedEquals(hands[id - 1]));
    }

    await game.join(5);
    expect(game.noteFor(5), contains('Spectating'));
    expect(game.toolbars[5]!.boardHints!.view, isNull);
    expect(_actions(game, 5), isEmpty);
    await game.leave(5);
    expect(game.round['turn'], 1);
    expect(game.cards, waiting);
  });

  test(
    'a disconnect after dealing pauses Whist even before the first move',
    () async {
      final game = await cardGame('whist', ids: [1, 2, 3, 4, 5]);
      addTearDown(game.dispose);
      await game.action(1, 'players');
      await _answer(game, 'bots_0');
      final dealt = game.cards;
      expect(game.toolbars[2]!.boardHints!.view, isNotNull);
      await game.leave(2);
      _expectHidden(game, 'A player left');
      // Neither the spectator nor a new connection reusing the channel
      // should inherit a hand that has been shown to somebody else.
      await game.join(2);
      await game.tap(0, 3);
      await game.action(5, 'new_deal');
      _expectHidden(game, 'A player left');
      expect(game.cards, dealt);

      await game.leave(1);
      expect(_actions(game, 2), isEmpty);
      expect(_actions(game, 3), contains('new_deal'));
      await game.action(3, 'new_deal');
      expect(game.round['turn'], 3);
      expect(game.round['bots'], 0);
      expect(game.cards, isNot(dealt));
      for (final player in game.players) {
        expect(game.toolbars[player]!.boardHints!.view, isNotNull);
      }
    },
  );

  test(
    'a fixed bot count survives loading and changing Doppelkopf rules',
    () async {
      final game = await cardGame('doppelkopf', ids: [1, 2, 3, 4]);
      addTearDown(game.dispose);
      await game.action(1, 'players');
      await _answer(game, 'bots_1');
      await game.tap(0, 3);
      expect(game.round['turn'], 2);
      expect(game.noteFor(4), contains('Spectating'));

      final restored = await cardGame(
        'doppelkopf',
        ids: [1, 2],
        saved: game.stored,
      );
      addTearDown(restored.dispose);
      _expectHidden(restored, 'Waiting for 1 more');
      expect(_actions(restored, 1), isNot(contains('confirm_seats')));
      await restored.action(1, 'confirm_seats');
      expect(restored.state.dialogs, isEmpty);
      await restored.join(3);
      await restored.join(4);
      _expectHidden(restored, 'Confirm seats');
      await restored.action(1, 'confirm_seats');
      await _answer(restored, 'resume');
      expect(restored.round, game.round);
      await restored.action(1, 'rules');
      await _answer(restored, 'short');
      expect(restored.round['variant'], 'short');
      expect(restored.round['humans'], 3);
      expect(restored.round['bots'], 1);
      expect(restored.cards['deal'], everyElement(hasLength(10)));
      expect(restored.noteFor(4), contains('Spectating'));

      await restored.action(1, 'players');
      await _answer(restored, 'auto');
      expect(restored.round['variant'], 'short');
      expect(restored.round['bots'], isNull);
      expect(restored.round['humans'], 4);
      expect(restored.toolbars[4]!.boardHints!.view, isNotNull);
    },
  );

  test(
    'only a previously unopened table can start directly on reload',
    () async {
      final game = await cardGame('whist');
      addTearDown(game.dispose);
      await game.action(1, 'players');
      await _answer(game, 'bots_2');
      _expectHidden(game, 'Waiting for 1 more');
      final ready = await cardGame('whist', ids: [1, 2], saved: game.stored);
      addTearDown(ready.dispose);
      expect(ready.round['turn'], 1);
      expect(ready.cards, game.cards);
      expect(ready.toolbars[2]!.boardHints!.view, isNotNull);

      await ready.leave(2);
      final paused = await cardGame('whist', ids: [1, 2], saved: ready.stored);
      addTearDown(paused.dispose);
      _expectHidden(paused, 'Confirm seats');
      final again = await cardGame('whist', ids: [1, 2], saved: paused.stored);
      addTearDown(again.dispose);
      _expectHidden(again, 'Confirm seats');
      await again.action(1, 'new_deal');
      expect(again.round['bots'], 2);
      expect(again.round['turn'], 1);
      expect(again.cards, isNot(game.cards));
    },
  );

  test('a saved hand needs host approval for the current seat order', () async {
    final game = await cardGame('whist', ids: [1, 2]);
    addTearDown(game.dispose);
    await game.tap(0, 3);
    final legacy = game.stored;
    (legacy['cards'] as Map)
      ..remove('exposed')
      ..['elapsedMs'] = 65000;
    final restored = await cardGame('whist', ids: [], saved: legacy);
    addTearDown(restored.dispose);
    await restored.join(7);
    await restored.join(9);
    await restored.join(4);
    await restored.plugin.collectState();
    expect(restored.round['elapsedMs'], 65000);
    _expectHidden(restored, 'Confirm seats');
    expect(_actions(restored, 7), contains('confirm_seats'));
    expect(_actions(restored, 9), isEmpty);
    await restored.action(9, 'confirm_seats');
    expect(restored.state.dialogs, isEmpty);
    await restored.action(7, 'confirm_seats');
    final first = restored.state.dialogs.single;
    expect(first.title, contains('Seat 1 · Player 7'));
    expect(first.title, contains('Seat 2 · Player 9'));
    expect(first.title, isNot(contains('Player 4')));
    await _answer(restored, 'resume', player: 9);
    expect(restored.state.dialogs.single.id, first.id);

    // The vacant seat is filled immediately, so the count stays the same.
    await restored.leave(9);
    expect(restored.state.dialogs, isEmpty);
    await restored.action(7, 'confirm_seats');
    final second = restored.state.dialogs.single;
    expect(second.id, isNot(first.id));
    expect(second.title, contains('Seat 2 · Player 4'));
    await restored.event(
      DialogCloseRequest(first.id, GameDialogValue(const {}, 'resume')),
      7,
    );
    expect(restored.state.dialogs.single.id, second.id);
    await _answer(restored, '', player: 7);
    await restored.tap(0, 3, player: 4);
    _expectHidden(restored, 'Confirm seats');
    for (final event in restored.sent.whereType<ToolbarUpdated>()) {
      expect(event.toolbar.boardHints?.view, isNull);
    }

    await restored.action(7, 'confirm_seats');
    await _answer(restored, 'resume', player: 7);
    expect(restored.cards, game.cards);
    expect(restored.round['turn'], 4);
    await Future<void>.delayed(const Duration(milliseconds: 15));
    await restored.plugin.collectState();
    expect(restored.round['elapsedMs'], greaterThan(65000));
    expect(restored.tableFor(7).cells, game.tableFor(1).cells);
    expect(restored.tableFor(4).cells, game.tableFor(2).cells);
    expect(_actions(restored, 7), isNot(contains('confirm_seats')));
  });

  test(
    'new deals seat the host and current players before lower IDs',
    () async {
      final game = await cardGame('whist', ids: [7, 11, 13]);
      addTearDown(game.dispose);
      await game.action(7, 'players');
      await _answer(game, 'bots_1', player: 7);
      await game.join(2);
      await game.action(7, 'new_deal');
      expect(game.round['turn'], 7);
      expect(game.noteFor(11), contains('Your seat · West'));
      expect(game.noteFor(13), contains('Your seat · North'));
      expect(game.noteFor(2), contains('Spectating'));
      await game.leave(7);
      await game.action(11, 'new_deal');
      expect(game.round['turn'], 11);
      expect(game.noteFor(13), contains('Your seat · West'));
      expect(game.noteFor(2), contains('Your seat · North'));
    },
  );

  for (final id in const [
    'bridge',
    'canasta',
    'crazy_eights',
    'cribbage',
    'doppelkopf',
    'durak',
    'euchre',
    'fifteen',
    'go_fish',
    'hearts',
    'old_maid',
    'poker',
    'rummy',
    'schafkopf',
    'schnapsen',
    'schwimmen',
    'sevens',
    'skat',
    'spades',
    'war',
    'whist',
  ]) {
    test(
      '$id auto seats up to its advertised limit and offers each bot count',
      () async {
        final file = File('../app/pack/modes/$id.json');
        final limit = GameModeMapper.fromJson(file.readAsStringSync())
            .players!
            .max!;
        final ids = [for (var i = 1; i <= limit + 1; i++) i];
        final game = await cardGame(id, ids: ids);
        addTearDown(game.dispose);
        expect(game.round['bots'], isNull);
        expect(game.round['humans'], limit);
        expect(game.round['turn'], inInclusiveRange(1, limit));
        for (final player in ids.take(limit)) {
          expect(game.toolbars[player]!.boardHints!.view, isNotNull);
        }
        expect(game.toolbars[ids.last]!.boardHints!.view, isNull);
        expect(game.noteFor(ids.last), contains('Spectating'));

        await game.action(1, 'players');
        expect(game.state.dialogs.single.actions!.map((choice) => choice.id), [
          'auto',
          for (var bots = 0; bots < limit; bots++) 'bots_$bots',
        ]);
        await _answer(game, 'bots_${limit - 1}');
        expect(game.round['humans'], 1);
        expect(game.round['turn'], 1);
        for (final player in ids.skip(1)) {
          expect(game.toolbars[player]!.boardHints!.view, isNull);
        }
      },
    );
  }
}
