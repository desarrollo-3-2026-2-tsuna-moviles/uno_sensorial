import 'dart:math';
import '../../models/card_model.dart';
import '../uno_deck.dart';
import 'uno_belief_tracker.dart';
import 'uno_bot_models.dart';
import 'uno_ismcts_engine.dart';
import 'uno_tactical_heuristic.dart';

/// Fachada unificada de Inteligencia Artificial para bots de UNO Sensorial (RF-15).
///
/// Soporta tres niveles de dificultad (`Fácil`, `Normal`, `Difícil`) usando
/// únicamente la observación pública sin trampas ([BotObservation]).
class UnoBotAI {
  final UnoIsMctsEngine _mctsEngine;

  UnoBotAI({UnoIsMctsEngine? mctsEngine})
      : _mctsEngine = mctsEngine ?? const UnoIsMctsEngine();

  /// Selecciona la decisión completa del bot para su turno actual.
  BotDecision chooseDecision(
    BotObservation obs, {
    required UnoBotDifficulty difficulty,
    UnoBeliefTracker? belief,
    Random? random,
  }) {
    final Random rng = random ?? Random();

    // 1. ¿Atrapar a un rival que olvidó cantar "¡UNO!"?
    final bool canCatch = obs.unoVulnerablePlayerId != null &&
        obs.unoVulnerablePlayerId != obs.botId;
    final bool shouldCatchUno = canCatch && _shouldCatchForDifficulty(difficulty, rng);

    // 2. Elegir la jugada según dificultad.
    final BotMove move;
    switch (difficulty) {
      case UnoBotDifficulty.easy:
        move = _pickEasyMove(obs, rng);
        break;
      case UnoBotDifficulty.normal:
        move = _pickNormalMove(obs, belief: belief, random: rng);
        break;
      case UnoBotDifficulty.hard:
        move = _mctsEngine.search(
          obs,
          belief: belief ?? UnoBeliefTracker(),
          random: rng,
        );
        break;
    }

    // 3. ¿Cantar "¡UNO!" antes de bajar de 2 a 1 carta?
    final bool shouldCallUno = !move.isDraw &&
        obs.botHand.length == 2 &&
        _shouldCallUnoForDifficulty(difficulty, rng);

    return BotDecision(
      move: move,
      shouldCallUno: shouldCallUno,
      shouldCatchUno: shouldCatchUno,
    );
  }

  BotMove _pickEasyMove(BotObservation obs, Random random) {
    final List<UnoCard> valid = obs.validCards;
    if (valid.isEmpty) {
      return const BotMove.draw();
    }
    final UnoCard chosen = valid[random.nextInt(valid.length)];
    if (chosen.type == UnoType.wild || chosen.type == UnoType.wildDrawFour) {
      final UnoColor wildColor = random.nextDouble() < 0.6
          ? UnoDeck.standardColors[random.nextInt(UnoDeck.standardColors.length)]
          : _mostFrequentColor(obs.botHand, excludingCardId: chosen.id);
      return BotMove.play(chosen, chosenColor: wildColor);
    }
    return BotMove.play(chosen);
  }

  BotMove _pickNormalMove(
    BotObservation obs, {
    UnoBeliefTracker? belief,
    required Random random,
  }) {
    final List<BotMove> moves = UnoTacticalHeuristic.generateLegalMoves(
      obs.botHand,
      obs.topCard,
      obs.activeColor,
      deduplicate: true,
    );
    if (moves.length == 1) return moves.first;

    BotMove bestMove = moves.first;
    double bestScore = double.negativeInfinity;

    for (final BotMove move in moves) {
      final double score = UnoTacticalHeuristic.scoreMove(obs, move, belief: belief) +
          random.nextDouble() * 0.5;
      if (score > bestScore) {
        bestScore = score;
        bestMove = move;
      }
    }
    return bestMove;
  }

  static UnoColor _mostFrequentColor(
    List<UnoCard> hand, {
    String? excludingCardId,
  }) {
    final Map<UnoColor, int> counts = <UnoColor, int>{
      for (final UnoColor c in UnoDeck.standardColors) c: 0,
    };
    for (final UnoCard c in hand) {
      if (excludingCardId != null && c.id == excludingCardId) continue;
      if (counts.containsKey(c.color)) {
        counts[c.color] = counts[c.color]! + 1;
      }
    }
    UnoColor best = UnoColor.red;
    int bestCount = -1;
    counts.forEach((UnoColor color, int count) {
      if (count > bestCount) {
        best = color;
        bestCount = count;
      }
    });
    return best;
  }

  static bool _shouldCatchForDifficulty(UnoBotDifficulty difficulty, Random random) {
    switch (difficulty) {
      case UnoBotDifficulty.easy:
        return random.nextDouble() < 0.20;
      case UnoBotDifficulty.normal:
        return random.nextDouble() < 0.75;
      case UnoBotDifficulty.hard:
        return true;
    }
  }

  static bool _shouldCallUnoForDifficulty(UnoBotDifficulty difficulty, Random random) {
    switch (difficulty) {
      case UnoBotDifficulty.easy:
        return random.nextDouble() < 0.60;
      case UnoBotDifficulty.normal:
        return random.nextDouble() < 0.90;
      case UnoBotDifficulty.hard:
        return true;
    }
  }
}
