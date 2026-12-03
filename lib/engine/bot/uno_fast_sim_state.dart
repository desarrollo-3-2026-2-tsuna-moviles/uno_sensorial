import 'dart:math';
import '../../models/card_model.dart';
import 'uno_bot_models.dart';
import 'uno_tactical_heuristic.dart';

/// Estado mutable y liviano de UNO diseñado exclusivamente para simulaciones (rollouts) de IS-MCTS.
///
/// Replica las reglas de [UnoRulesEngine] (RF-10, RF-11, RF-12, RF-14) sin asignaciones de UI.
class UnoFastSimState {
  final List<List<UnoCard>> hands;
  final List<UnoCard> deck;
  final List<UnoCard> discardPile;
  UnoColor activeColor;
  int currentTurn;
  bool isClockwise;
  int? winnerIndex;

  UnoFastSimState({
    required this.hands,
    required this.deck,
    required this.discardPile,
    required this.activeColor,
    required this.currentTurn,
    required this.isClockwise,
    this.winnerIndex,
  });

  UnoCard? get topCard => discardPile.isEmpty ? null : discardPile.last;
  bool get isTerminal => winnerIndex != null;
  int get playerCount => hands.length;

  /// Devuelve el índice del jugador desplazado [steps] turnos desde [currentTurn].
  int playerIndexAtOffset(int steps) {
    final int n = hands.length;
    final int delta = isClockwise ? steps : -steps;
    return ((currentTurn + delta) % n + n) % n;
  }

  /// Genera las jugadas legales deduplicadas para el jugador en turno.
  List<BotMove> legalMovesForCurrent() {
    return UnoTacticalHeuristic.generateLegalMoves(
      hands[currentTurn],
      topCard,
      activeColor,
      deduplicate: true,
    );
  }

  /// Aplica [move] al estado actual respetando las reglas exactas de [UnoRulesEngine].
  void applyMove(BotMove move, Random random) {
    if (isTerminal) return;

    if (move.isDraw) {
      final UnoCard? drawn = _drawOne(random);
      if (drawn != null) {
        hands[currentTurn].add(drawn);
      }
      _advanceTurn(1);
      return;
    }

    final UnoCard moveCard = move.card!;
    final List<UnoCard> hand = hands[currentTurn];
    int cardIdx = hand.indexWhere((UnoCard c) => c.id == moveCard.id);
    if (cardIdx < 0) {
      cardIdx = hand.indexWhere(
        (UnoCard c) =>
            c.color == moveCard.color &&
            c.type == moveCard.type &&
            c.number == moveCard.number,
      );
    }
    if (cardIdx < 0) {
      // Respaldo seguro si la carta no estuviera presente.
      _advanceTurn(1);
      return;
    }

    final UnoCard played = hand.removeAt(cardIdx);
    discardPile.add(played);

    if (hand.isEmpty) {
      if (played.color != UnoColor.wild) {
        activeColor = played.color;
      } else if (move.chosenColor != null && move.chosenColor != UnoColor.wild) {
        activeColor = move.chosenColor!;
      }
      winnerIndex = currentTurn;
      return;
    }

    switch (played.type) {
      case UnoType.number:
        activeColor = played.color;
        _advanceTurn(1);
        break;

      case UnoType.skip:
        activeColor = played.color;
        _advanceTurn(2);
        break;

      case UnoType.reverse:
        activeColor = played.color;
        isClockwise = !isClockwise;
        _advanceTurn(hands.length == 2 ? 2 : 1);
        break;

      case UnoType.drawTwo:
        activeColor = played.color;
        final int target = playerIndexAtOffset(1);
        _giveCards(target, 2, random);
        _advanceTurn(2);
        break;

      case UnoType.wild:
        activeColor = (move.chosenColor != null && move.chosenColor != UnoColor.wild)
            ? move.chosenColor!
            : UnoColor.red;
        _advanceTurn(1);
        break;

      case UnoType.wildDrawFour:
        activeColor = (move.chosenColor != null && move.chosenColor != UnoColor.wild)
            ? move.chosenColor!
            : UnoColor.red;
        final int target = playerIndexAtOffset(1);
        _giveCards(target, 4, random);
        _advanceTurn(2);
        break;
    }
  }

  UnoCard? _drawOne(Random random) {
    if (deck.isEmpty && discardPile.length > 1) {
      final UnoCard top = discardPile.removeLast();
      deck.addAll(discardPile);
      discardPile
        ..clear()
        ..add(top);
      deck.shuffle(random);
    }
    return deck.isEmpty ? null : deck.removeLast();
  }

  void _giveCards(int targetIdx, int count, Random random) {
    for (int i = 0; i < count; i++) {
      final UnoCard? c = _drawOne(random);
      if (c == null) break;
      hands[targetIdx].add(c);
    }
  }

  void _advanceTurn(int steps) {
    final int n = hands.length;
    if (n == 0) return;
    final int delta = isClockwise ? steps : -steps;
    currentTurn = ((currentTurn + delta) % n + n) % n;
  }

  UnoFastSimState clone() {
    return UnoFastSimState(
      hands: <List<UnoCard>>[
        for (final List<UnoCard> h in hands) List<UnoCard>.of(h),
      ],
      deck: List<UnoCard>.of(deck),
      discardPile: List<UnoCard>.of(discardPile),
      activeColor: activeColor,
      currentTurn: currentTurn,
      isClockwise: isClockwise,
      winnerIndex: winnerIndex,
    );
  }
}
