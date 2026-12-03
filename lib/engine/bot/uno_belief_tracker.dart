import 'dart:math';
import '../../models/card_model.dart';
import '../uno_deck.dart';
import 'uno_bot_models.dart';

/// Mundo determinizado muestreado para una iteración de IS-MCTS.
class DeterminizedWorld {
  final List<List<UnoCard>> hands;
  final List<UnoCard> drawPile;

  const DeterminizedWorld({
    required this.hands,
    required this.drawPile,
  });
}

/// Rastreador de creencias ("Belief State") basado en conteo de cartas y eventos públicos.
///
/// Infiere qué colores probablemente **no** tiene un rival (cuando roba carta)
/// y qué colores prefiere (cuando elige color tras jugar un comodín), sin hacer trampa.
class UnoBeliefTracker {
  static const double _minWeight = 0.08;
  static const double _maxWeight = 3.5;

  final Map<String, Map<UnoColor, double>> _colorWeights = <String, Map<UnoColor, double>>{};

  /// Reinicia las creencias para una nueva partida con [playerIds].
  void reset({required List<String> playerIds}) {
    _colorWeights.clear();
    for (final String id in playerIds) {
      _colorWeights[id] = _defaultWeights();
    }
  }

  Map<UnoColor, double> _ensurePlayer(String playerId) {
    return _colorWeights.putIfAbsent(playerId, _defaultWeights);
  }

  static Map<UnoColor, double> _defaultWeights() => <UnoColor, double>{
        for (final UnoColor c in UnoDeck.standardColors) c: 1.0,
      };

  /// Registra una carta jugada públicamente por [playerId].
  void recordPlay({
    required String playerId,
    required UnoCard card,
    UnoColor? chosenWildColor,
  }) {
    final Map<UnoColor, double> weights = _ensurePlayer(playerId);

    // Suavizado ligero hacia 1.0 para decaer observaciones antiguas.
    for (final UnoColor c in UnoDeck.standardColors) {
      weights[c] = weights[c]! * 0.92 + 0.08;
    }

    if (chosenWildColor != null && chosenWildColor != UnoColor.wild) {
      final double boosted = (weights[chosenWildColor]! * 1.8).clamp(_minWeight, _maxWeight);
      weights[chosenWildColor] = boosted;
    }
  }

  /// Registra que [playerId] robó una carta porque no pudo (o no quiso) jugar sobre [activeColor].
  void recordDraw({
    required String playerId,
    required UnoColor activeColor,
    required UnoCard? topCard,
  }) {
    final Map<UnoColor, double> weights = _ensurePlayer(playerId);
    if (activeColor != UnoColor.wild && weights.containsKey(activeColor)) {
      weights[activeColor] = (weights[activeColor]! * 0.15).clamp(_minWeight, _maxWeight);
    }
  }

  /// Registra un robo por penalización (+2, +4 o fallo de UNO), suavizando vacíos de color.
  void recordPenaltyDraw({
    required String playerId,
    required int count,
  }) {
    if (count <= 0) return;
    final Map<UnoColor, double> weights = _ensurePlayer(playerId);
    final double alpha = min(0.7, 0.2 * count);
    for (final UnoColor c in UnoDeck.standardColors) {
      weights[c] = weights[c]! * (1.0 - alpha) + 1.0 * alpha;
    }
  }

  /// Peso relativo estimado de que [playerId] tenga cartas de [color] (`1.0` = neutral).
  double colorWeight(String playerId, UnoColor color) {
    if (color == UnoColor.wild) return 0.9;
    return _colorWeights[playerId]?[color] ?? 1.0;
  }

  /// Calcula el multiconjunto exacto de cartas no vistas (mazo + manos rivales)
  /// restando la mano del bot y la pila de descarte al mazo completo.
  List<UnoCard> computeUnseenPool(BotObservation obs) {
    final List<UnoCard> fullPool = UnoDeck.generate(
      deckCount: obs.deckCountMultiplier,
      shuffle: false,
    );

    final Set<String> knownIds = <String>{
      for (final UnoCard c in obs.botHand) c.id,
      for (final UnoCard c in obs.discardPile) c.id,
    };

    // Primero intentamos eliminar por ID exacto; si un test usó IDs personalizados,
    // hacemos fallback por firma (color, type, number).
    final List<UnoCard> remaining = <UnoCard>[];
    final List<UnoCard> unmatchedKnown = <UnoCard>[];

    for (final UnoCard c in obs.botHand) {
      if (!fullPool.any((UnoCard f) => f.id == c.id)) {
        unmatchedKnown.add(c);
      }
    }
    for (final UnoCard c in obs.discardPile) {
      if (!fullPool.any((UnoCard f) => f.id == c.id)) {
        unmatchedKnown.add(c);
      }
    }

    for (final UnoCard c in fullPool) {
      if (knownIds.contains(c.id)) continue;
      remaining.add(c);
    }

    for (final UnoCard known in unmatchedKnown) {
      final int idx = remaining.indexWhere(
        (UnoCard r) =>
            r.color == known.color && r.type == known.type && r.number == known.number,
      );
      if (idx >= 0) {
        remaining.removeAt(idx);
      }
    }

    return remaining;
  }

  /// Muestrea un mundo determinizado consistente con [obs] y las creencias actuales.
  DeterminizedWorld sampleWorld(BotObservation obs, Random random) {
    final List<UnoCard> pool = computeUnseenPool(obs);
    final int n = obs.players.length;
    final int botIdx = obs.botIndex;

    final List<List<UnoCard>> hands = List<List<UnoCard>>.generate(
      n,
      (int i) => i == botIdx ? List<UnoCard>.of(obs.botHand) : <UnoCard>[],
    );

    final List<int> opponentIndices = <int>[
      for (int i = 0; i < n; i++)
        if (i != botIdx) i,
    ]..shuffle(random);

    for (final int oppIdx in opponentIndices) {
      final BotPlayerSummary opp = obs.players[oppIdx];
      final int needed = opp.cardCount;
      for (int k = 0; k < needed; k++) {
        if (pool.isEmpty) {
          // Respaldo seguro para estados artificiales de prueba con mazos muy pequeños.
          hands[oppIdx].add(
            UnoCard(
              id: 'sim_pad_${oppIdx}_$k',
              color: UnoDeck.standardColors[random.nextInt(UnoDeck.standardColors.length)],
              type: UnoType.number,
              number: random.nextInt(10),
            ),
          );
          continue;
        }
        final int pickedIdx = _weightedPickIndex(pool, opp.id, random);
        hands[oppIdx].add(pool.removeAt(pickedIdx));
      }
    }

    pool.shuffle(random);
    return DeterminizedWorld(hands: hands, drawPile: pool);
  }

  int _weightedPickIndex(List<UnoCard> pool, String playerId, Random random) {
    if (pool.length == 1) return 0;
    double total = 0.0;
    for (int i = 0; i < pool.length; i++) {
      total += colorWeight(playerId, pool[i].color);
    }
    if (total <= 0.0) return random.nextInt(pool.length);

    double target = random.nextDouble() * total;
    for (int i = 0; i < pool.length; i++) {
      target -= colorWeight(playerId, pool[i].color);
      if (target <= 0.0) return i;
    }
    return pool.length - 1;
  }
}
