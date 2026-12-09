import 'dart:math';
import '../../models/card_model.dart';
import 'uno_belief_tracker.dart';
import 'uno_bot_models.dart';
import 'uno_fast_sim_state.dart';
import 'uno_tactical_heuristic.dart';

class _IsMctsNode {
  final String? actionKey;
  final _IsMctsNode? parent;
  final int actingPlayerIndex;
  final List<double> totalRewards;
  final Map<String, _IsMctsNode> children = <String, _IsMctsNode>{};

  int visits = 0;
  int availability = 0;

  _IsMctsNode({
    required this.actionKey,
    required this.parent,
    required this.actingPlayerIndex,
    required int playerCount,
  }) : totalRewards = List<double>.filled(playerCount, 0.0);
}

/// Motor de búsqueda Determinized Information-Set MCTS (IS-MCTS) con Max^N para N jugadores.
///
/// Utiliza muestreo ponderado por creencias (`UnoBeliefTracker`), UCB1 ajustado por
/// disponibilidad (Cowling et al.) y rollouts tácticos acotados por presupuesto de tiempo.
class UnoIsMctsEngine {
  final int maxIterations;
  final Duration timeBudget;
  final int maxRolloutDepth;
  final double explorationC;

  const UnoIsMctsEngine({
    this.maxIterations = 240,
    this.timeBudget = const Duration(milliseconds: 35),
    this.maxRolloutDepth = 16,
    this.explorationC = 0.7,
  });

  /// Ejecuta IS-MCTS desde [obs] y devuelve la mejor jugada encontrada dentro del presupuesto.
  BotMove search(
    BotObservation obs, {
    required UnoBeliefTracker belief,
    required Random random,
  }) {
    final List<BotMove> rootMoves = UnoTacticalHeuristic.generateLegalMoves(
      obs.botHand,
      obs.topCard,
      obs.activeColor,
      deduplicate: true,
    );

    if (rootMoves.length == 1) {
      return rootMoves.first;
    }

    // Victoria inmediata sin desperdiciar presupuesto de búsqueda.
    if (obs.botHand.length == 1) {
      for (final BotMove m in rootMoves) {
        if (!m.isDraw) return m;
      }
    }

    final int playerCount = obs.players.length;
    final int botIdx = obs.botIndex;
    final _IsMctsNode root = _IsMctsNode(
      actionKey: null,
      parent: null,
      actingPlayerIndex: botIdx,
      playerCount: playerCount,
    );

    final Stopwatch stopwatch = Stopwatch()..start();
    int iteration = 0;

    while (iteration < maxIterations && stopwatch.elapsed < timeBudget) {
      iteration++;

      final DeterminizedWorld world = belief.sampleWorld(obs, random);
      final UnoFastSimState state = UnoFastSimState(
        hands: world.hands,
        deck: world.drawPile,
        discardPile: List<UnoCard>.of(obs.discardPile),
        activeColor: obs.activeColor,
        currentTurn: obs.currentTurnIndex,
        isClockwise: obs.isClockwise,
      );

      _IsMctsNode node = root;

      // 1. Selección (IS-MCTS: solo se consideran hijos legales en esta determinización).
      while (!state.isTerminal) {
        final List<BotMove> legal = state.legalMovesForCurrent();
        final List<BotMove> untried = <BotMove>[];
        for (final BotMove m in legal) {
          if (!node.children.containsKey(m.actionKey)) {
            untried.add(m);
          }
        }

        if (untried.isNotEmpty) {
          // 2. Expansión: expandir una jugada aún no explorada.
          final BotMove chosen = untried[random.nextInt(untried.length)];
          final int actor = state.currentTurn;
          final _IsMctsNode child = _IsMctsNode(
            actionKey: chosen.actionKey,
            parent: node,
            actingPlayerIndex: actor,
            playerCount: playerCount,
          );
          child.availability = 1;
          node.children[chosen.actionKey] = child;
          state.applyMove(chosen, random);
          node = child;
          break;
        }

        // Todos los movimientos legales ya están expandidos -> selección UCB1.
        final int actor = state.currentTurn;
        _IsMctsNode? bestChild;
        BotMove? bestMove;
        double bestUcb = double.negativeInfinity;

        for (final BotMove m in legal) {
          final _IsMctsNode child = node.children[m.actionKey]!;
          child.availability++;
          final double exploitation =
              child.visits > 0 ? (child.totalRewards[actor] / child.visits) : 0.5;
          final double exploration = child.visits > 0
              ? explorationC * sqrt(log(child.availability) / child.visits)
              : 1.0;
          final double ucb = exploitation + exploration;
          if (ucb > bestUcb) {
            bestUcb = ucb;
            bestChild = child;
            bestMove = m;
          }
        }

        if (bestChild == null || bestMove == null) break;
        state.applyMove(bestMove, random);
        node = bestChild;
      }

      // 3. Rollout táctico acotado por profundidad.
      int depth = 0;
      while (!state.isTerminal && depth < maxRolloutDepth) {
        final List<BotMove> legal = state.legalMovesForCurrent();
        final BotMove rolloutMove =
            UnoTacticalHeuristic.pickRolloutMove(state, legal, random);
        state.applyMove(rolloutMove, random);
        depth++;
      }

      // 4. Evaluación Max^N para todos los jugadores.
      final List<double> rewards = <double>[
        for (int p = 0; p < playerCount; p++)
          UnoTacticalHeuristic.evaluateStateForPlayer(state, p),
      ];

      // 5. Retropropagación.
      _IsMctsNode? cursor = node;
      while (cursor != null) {
        cursor.visits++;
        for (int p = 0; p < playerCount; p++) {
          cursor.totalRewards[p] += rewards[p];
        }
        cursor = cursor.parent;
      }
    }

    // Selección final del hijo más robusto (mayor número de visitas, desempate por valor y heurística).
    BotMove bestRootMove = rootMoves.first;
    int bestVisits = -1;
    double bestTieScore = double.negativeInfinity;

    for (final BotMove m in rootMoves) {
      final _IsMctsNode? child = root.children[m.actionKey];
      final int visits = child?.visits ?? 0;
      final double meanReward =
          (child != null && child.visits > 0) ? child.totalRewards[botIdx] / child.visits : 0.0;
      final double heuristic =
          UnoTacticalHeuristic.scoreMove(obs, m, belief: belief) * 0.001;
      final double tieScore = meanReward + heuristic;

      if (visits > bestVisits || (visits == bestVisits && tieScore > bestTieScore)) {
        bestVisits = visits;
        bestTieScore = tieScore;
        bestRootMove = m;
      }
    }

    return bestRootMove;
  }
}
