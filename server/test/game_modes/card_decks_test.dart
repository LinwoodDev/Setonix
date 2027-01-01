import 'dart:io';

import 'package:setonix_api/setonix_api.dart';
import 'package:test/test.dart';

void main() {
  String read(String path) => File('../app/pack/$path.json').readAsStringSync();

  final cards = FigureDefinitionMapper.fromJson(read('figures/cards'));
  final labels = PackTranslationMapper.fromJson(read('translations/en'));
  const suits = ['heart', 'diamond', 'club', 'spade'];
  const jokers = ['joker-red', 'joker-black', 'joker-mixed'];

  List<String> deck(int low, {int copies = 1}) => [
    for (final suit in suits)
      for (var copy = 0; copy < copies; copy++) ...[
        for (var rank = low; rank <= 10; rank++) '$suit-$rank',
        for (final rank in ['jack', 'queen', 'king', 'ace']) '$suit-$rank',
      ],
  ];

  for (final entry in {
    'poker': deck(2),
    'full': [...deck(2), ...jokers],
    'skat': deck(7),
    'schnapsen': deck(10),
    'euchre': deck(9),
    'durak': deck(6),
    'doko': deck(10, copies: 2),
    'doko9': deck(9, copies: 2),
  }.entries) {
    test('${entry.key} contains the complete deck in one stack', () {
      final figures = DeckDefinitionMapper.fromJson(read('decks/${entry.key}'))
          .figures;
      expect(figures.map((f) => f.name), everyElement('cards'));
      expect(
        figures.map((f) => f.position),
        everyElement(VectorDefinition.zero),
      );
      expect(figures.map((f) => f.variation), unorderedEquals(entry.value));
      final name = labels.decks[entry.key]!.name;
      expect(name, isNotEmpty);
      if (entry.key.startsWith('doko')) expect(name, contains('Doppelkopf'));
    });
  }

  test('each card has a label and a distinct face separate from the back', () {
    final sprites = {(cards.back.texture, cards.back.offset)};
    for (final id in [...deck(2), ...jokers]) {
      final face = cards.variations[id]!;
      expect(sprites.add((face.texture, face.offset)), isTrue, reason: id);
      expect(labels.figures['cards']!.variations[id]!.name, isNotEmpty);
    }
  });
}
