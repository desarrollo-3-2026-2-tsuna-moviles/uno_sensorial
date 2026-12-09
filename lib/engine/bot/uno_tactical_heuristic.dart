import 'dart:math';
import '../../models/card_model.dart';
import '../uno_deck.dart';
import '../uno_rules_engine.dart';
import 'uno_belief_tracker.dart';
import 'uno_bot_models.dart';
import 'uno_fast_sim_state.dart';

/// Heurística táctica de UNO y evaluador de estado para rollouts de IS-MCTS.
class UnoTacticalHeuristic {
  UnoTacticalHeuristic._();

  /// Genera todas las jugadas legales para [hand] sobre [topCard] y [activeColor].
  ///
  /// Cuando [deduplicate] es `true`, conserva un único representante por `actionKey`
  /// para reducir drásticamente el factor de ramificación en búsqueda y puntuación.
  static List<BotMove> generateLegalMoves(
    List<UnoCard> hand,
    UnoCard? topCard,
    UnoColor activeColor, {
    bool deduplicate = true,
  }) {
    final List<UnoCard> playable = hand
        .where(
          (UnoCard c) => UnoRulesEngine.isCardPlayable(
            c,
            topCard: topCard,
            activeColor: activeColor,
          ),
        )
        .toList(growable: false);

    if (playable.isEmpty) {
      return const <BotMove>[BotMove.draw()];
    }

    final List<BotMove> moves = <BotMove>[];
    final Set<String>? seenKeys = deduplicate ? <String>{} : null;

    for (final UnoCard card in playable) {
      if (card.type == UnoType.wild || card.type == UnoType.wildDrawFour) {
        if (hand.length == 1) {
          // Victoria inmediata: el color elegido es irrelevante, basta 1 rama.
          final BotMove winMove = BotMove.play(card, chosenColor: UnoColor.red);
          if (seenKeys == null || seenKeys.add(winMove.actionKey)) {
            moves.add(winMove);
          }
        } else {
          for (final UnoColor color in UnoDeck.standardColors) {
            final BotMove wildMove = BotMove.play(card, chosenColor: color);
            if (seenKeys == null || seenKeys.add(wildMove.actionKey)) {
              moves.add(wildMove);
            }
          }
        }
      } else {
        final BotMove move = BotMove.play(card);
        if (seenKeys == null || seenKeys.add(move.actionKey)) {
          moves.add(move);
        }
      }
    }

    return moves;
  }

  /// Puntúa una jugada [move] desde la perspectiva de [obs] (usado por `Normal` y desempates).
  static double scoreMove(
    BotObservation obs,
    BotMove move, {
    UnoBeliefTracker? belief,
  }) {
    if (move.isDraw) return -100.0;

    final UnoCard card = move.card!;
    if (obs.botHand.length == 1) return 10000.0;

    final BotPlayerSummary nextPlayer = obs.playerAtOffset(1);
    final BotPlayerSummary prevPlayer = obs.playerAtOffset(-1);
    final int playerCount = obs.players.length;

    // Contar colores restantes en la mano después de jugar [card].
    final Map<UnoColor, int> remainingColorCounts = <UnoColor, int>{
      for (final UnoColor c in UnoDeck.standardColors) c: 0,
    };
    bool skippedPlayedCard = false;
    for (final UnoCard c in obs.botHand) {
      if (!skippedPlayedCard && c.id == card.id) {
        skippedPlayedCard = true;
        continue;
      }
      if (remainingColorCounts.containsKey(c.color)) {
        remainingColorCounts[c.color] = remainingColorCounts[c.color]! + 1;
      }
    }

    final UnoColor resultingColor =
        (move.chosenColor != null && move.chosenColor != UnoColor.wild)
            ? move.chosenColor!
            : (card.color == UnoColor.wild ? obs.activeColor : card.color);

    double score = 0.0;

    // 1. Defensa urgente si el siguiente jugador está a 1 o 2 cartas.
    if (nextPlayer.cardCount == 1) {
      switch (card.type) {
        case UnoType.wildDrawFour:
          score += 80.0;
          break;
        case UnoType.drawTwo:
          score += 65.0;
          break;
        case UnoType.skip:
          score += 55.0;
          break;
        case UnoType.reverse:
          score += 45.0;
          break;
        case UnoType.number:
        case UnoType.wild:
          break;
      }
    } else if (nextPlayer.cardCount == 2) {
      switch (card.type) {
        case UnoType.wildDrawFour:
          score += 35.0;
          break;
        case UnoType.drawTwo:
          score += 30.0;
          break;
        case UnoType.skip:
          score += 24.0;
          break;
        case UnoType.reverse:
          score += 18.0;
          break;
        case UnoType.number:
        case UnoType.wild:
          break;
      }
    }

    // 2. En 3+ jugadores, evitar devolver el turno a un jugador anterior con pocas cartas.
    if (playerCount >= 3 && card.type == UnoType.reverse) {
      if (prevPlayer.cardCount == 1) {
        score -= 60.0;
      } else if (prevPlayer.cardCount == 2) {
        score -= 25.0;
      }
    }

    // 3. En 1v1, las cartas de salto/reversa/+2/+4 dan un turno consecutivo extra.
    if (playerCount == 2 &&
        (card.type == UnoType.skip ||
            card.type == UnoType.reverse ||
            card.type == UnoType.drawTwo ||
            card.type == UnoType.wildDrawFour)) {
      score += 18.0;
    }

    // 4. Conservar comodines cuando hay cartas de color y no hay amenaza inmediata.
    if (obs.botHand.length > 2 && nextPlayer.cardCount > 2) {
      if (card.type == UnoType.wild) {
        score -= 22.0;
      } else if (card.type == UnoType.wildDrawFour) {
        score -= 32.0;
      }
    }

    // 5. Control de color: favorecer el color donde el bot tiene más cartas.
    final int dominantRemaining = remainingColorCounts[resultingColor] ?? 0;
    score += 8.0 * dominantRemaining;

    if (obs.activeColor != UnoColor.wild && resultingColor != obs.activeColor) {
      final int currentColorCount = remainingColorCounts[obs.activeColor] ?? 0;
      if (dominantRemaining > currentColorCount) {
        score += 6.0;
      }
    }

    // 6. Descarga de cartas difíciles o de alto valor.
    if (card.type == UnoType.number) {
      final int n = card.number ?? 0;
      if (n == 0) {
        score += 4.0; // Solo hay una copia de 0 por color.
      } else {
        score += 0.6 * n;
      }
    } else if (card.color != UnoColor.wild && nextPlayer.cardCount > 2) {
      // Ligeramente preferible guardar una carta de acción defensiva si tenemos números.
      score += 1.5;
    }

    // 7. Presión basada en creencias (Belief-Aware Starvation).
    if (belief != null && resultingColor != UnoColor.wild) {
      final double wNext = belief.colorWeight(nextPlayer.id, resultingColor);
      if (wNext < 0.5) {
        score += 14.0 * (1.0 - wNext);
      } else if (wNext > 1.3) {
        score -= 10.0 * min(1.5, wNext - 1.0);
      }
    }

    return score;
  }

  /// Política rápida de rollout para simulaciones de IS-MCTS.
  static BotMove pickRolloutMove(
    UnoFastSimState state,
    List<BotMove> legalMoves,
    Random random, {
    double epsilon = 0.15,
  }) {
    if (legalMoves.length == 1) return legalMoves.first;
    if (random.nextDouble() < epsilon) {
      return legalMoves[random.nextInt(legalMoves.length)];
    }

    final int playerIdx = state.currentTurn;
    final List<UnoCard> hand = state.hands[playerIdx];
    final int nextIdx = state.playerIndexAtOffset(1);
    final int nextCount = state.hands[nextIdx].length;

    // Contar colores en la mano actual.
    final Map<UnoColor, int> colorCounts = <UnoColor, int>{
      for (final UnoColor c in UnoDeck.standardColors) c: 0,
    };
    for (final UnoCard c in hand) {
      if (colorCounts.containsKey(c.color)) {
        colorCounts[c.color] = colorCounts[c.color]! + 1;
      }
    }

    BotMove best = legalMoves.first;
    double bestScore = double.negativeInfinity;

    for (final BotMove m in legalMoves) {
      if (m.isDraw) continue;
      final UnoCard card = m.card!;
      if (hand.length == 1) return m;

      double s = 0.0;
      final UnoColor resColor =
          (m.chosenColor != null && m.chosenColor != UnoColor.wild)
              ? m.chosenColor!
              : card.color;

      if (nextCount <= 2) {
        if (card.type == UnoType.wildDrawFour) s += 50.0;
        if (card.type == UnoType.drawTwo) s += 40.0;
        if (card.type == UnoType.skip) s += 32.0;
        if (card.type == UnoType.reverse) s += 24.0;
      }

      if (hand.length > 2 && nextCount > 2) {
        if (card.type == UnoType.wild) s -= 18.0;
        if (card.type == UnoType.wildDrawFour) s -= 26.0;
      }

      s += 5.0 * (colorCounts[resColor] ?? 0);
      if (card.type == UnoType.number) {
        s += 0.4 * (card.number ?? 0);
      }

      if (s > bestScore) {
        bestScore = s;
        best = m;
      }
    }

    return best;
  }

  /// Evalúa el estado [state] para el jugador [playerIndex] en el rango `[0.0, 1.0]`.
  static double evaluateStateForPlayer(UnoFastSimState state, int playerIndex) {
    if (state.winnerIndex != null) {
      return state.winnerIndex == playerIndex ? 1.0 : 0.0;
    }

    final List<UnoCard> myHand = state.hands[playerIndex];
    final int myCount = myHand.length;

    int minOppCount = 999;
    for (int i = 0; i < state.hands.length; i++) {
      if (i == playerIndex) continue;
      if (state.hands[i].length < minOppCount) {
        minOppCount = state.hands[i].length;
      }
    }

    double quality = 0.0;
    final Map<UnoColor, int> colorCounts = <UnoColor, int>{
      for (final UnoColor c in UnoDeck.standardColors) c: 0,
    };
    for (final UnoCard c in myHand) {
      if (c.type == UnoType.wild || c.type == UnoType.wildDrawFour) {
        quality += 0.35;
      } else if (c.type != UnoType.number) {
        quality += 0.18;
      }
      if (colorCounts.containsKey(c.color)) {
        colorCounts[c.color] = colorCounts[c.color]! + 1;
      }
    }

    int maxColor = 0;
    for (final int count in colorCounts.values) {
      if (count > maxColor) maxColor = count;
    }
    if (myCount > 0) {
      quality += 0.5 * (maxColor / myCount);
    }

    if (state.currentTurn == playerIndex) {
      quality += 0.25;
    }

    final double rawAdvantage = (minOppCount - myCount) + quality;
    final double prob = 1.0 / (1.0 + exp(-0.42 * rawAdvantage));
    return prob.clamp(0.02, 0.98);
  }
}
