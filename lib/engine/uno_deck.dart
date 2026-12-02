import 'dart:math';
import '../models/card_model.dart';

/// Generador del mazo estándar de UNO de 108 cartas (RF-09) en Dart puro.
///
/// Composición por cada mazo estándar (108 cartas):
/// - Por cada uno de los 4 colores (`red`, `blue`, `green`, `yellow`):
///   - 1 carta del número `0`
///   - 2 cartas de cada número del `1` al `9` (18 cartas)
///   - 2 cartas `skip` (Salta)
///   - 2 cartas `reverse` (Reversa)
///   - 2 cartas `drawTwo` (+2)
///   Total por color: 25 cartas (25 × 4 = 100 cartas de color).
/// - 4 cartas `wild` (Comodín)
/// - 4 cartas `wildDrawFour` (Comodín +4)
/// Total: 108 cartas.
class UnoDeck {
  UnoDeck._();

  static const int standardDeckSize = 108;
  static const int defaultCardsPerPlayer = 7;
  static const int minDrawReserve = 20;

  static const List<UnoColor> standardColors = <UnoColor>[
    UnoColor.red,
    UnoColor.blue,
    UnoColor.green,
    UnoColor.yellow,
  ];

  /// Calcula cuántos mazos de 108 cartas se necesitan para [playerCount] jugadores
  /// manteniendo [cardsPerPlayer] cartas por jugador y al menos [reserveCards] para robar.
  ///
  /// Con 2..12 jugadores y 7 cartas cada uno devuelve `1` (108 cartas).
  /// Con 13..28 jugadores devuelve `2` (216 cartas), etc.
  static int requiredDeckCount(
    int playerCount, {
    int cardsPerPlayer = defaultCardsPerPlayer,
    int reserveCards = minDrawReserve,
  }) {
    if (playerCount <= 0) return 1;
    final int needed = playerCount * cardsPerPlayer + reserveCards;
    final int decks = (needed / standardDeckSize).ceil();
    return decks < 1 ? 1 : decks;
  }

  /// Genera [deckCount] mazos estándar de 108 cartas y los baraja si [shuffle] es `true`.
  static List<UnoCard> generate({
    int deckCount = 1,
    Random? random,
    bool shuffle = true,
  }) {
    if (deckCount < 1) {
      throw ArgumentError.value(deckCount, 'deckCount', 'Debe haber al menos 1 mazo');
    }

    final List<UnoCard> cards = <UnoCard>[];
    for (int d = 0; d < deckCount; d++) {
      int idx = 0;
      for (final UnoColor color in standardColors) {
        // Un 0 por color
        cards.add(UnoCard(
          id: 'd${d}_c${idx++}',
          color: color,
          type: UnoType.number,
          number: 0,
        ));

        // Dos copias de 1..9 por color
        for (int n = 1; n <= 9; n++) {
          for (int copy = 0; copy < 2; copy++) {
            cards.add(UnoCard(
              id: 'd${d}_c${idx++}',
              color: color,
              type: UnoType.number,
              number: n,
            ));
          }
        }

        // Dos copias de cada carta de acción por color
        for (int copy = 0; copy < 2; copy++) {
          cards.add(UnoCard(id: 'd${d}_c${idx++}', color: color, type: UnoType.skip));
          cards.add(UnoCard(id: 'd${d}_c${idx++}', color: color, type: UnoType.reverse));
          cards.add(UnoCard(id: 'd${d}_c${idx++}', color: color, type: UnoType.drawTwo));
        }
      }

      // 4 Comodines y 4 Comodines +4
      for (int i = 0; i < 4; i++) {
        cards.add(UnoCard(id: 'd${d}_c${idx++}', color: UnoColor.wild, type: UnoType.wild));
        cards.add(UnoCard(id: 'd${d}_c${idx++}', color: UnoColor.wild, type: UnoType.wildDrawFour));
      }
    }

    if (shuffle) {
      cards.shuffle(random ?? Random());
    }
    return cards;
  }
}
