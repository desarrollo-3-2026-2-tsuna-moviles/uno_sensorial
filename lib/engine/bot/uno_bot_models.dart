import '../../models/card_model.dart';
import '../../models/player_model.dart';
import '../uno_rules_engine.dart';

/// Niveles de dificultad de la IA para los bots de UNO (RF-15).
enum UnoBotDifficulty {
  easy,
  normal,
  hard;

  /// Mapea la etiqueta de UI (`'Fácil'`, `'Normal'`, `'Difícil'`) al enum.
  static UnoBotDifficulty fromLabel(String label) {
    final String normalized = label.trim().toLowerCase();
    if (normalized == 'fácil' || normalized == 'facil' || normalized == 'easy') {
      return UnoBotDifficulty.easy;
    }
    if (normalized == 'difícil' || normalized == 'dificil' || normalized == 'hard') {
      return UnoBotDifficulty.hard;
    }
    return UnoBotDifficulty.normal;
  }
}

/// Representa una acción legal de un bot: jugar [card] (y elegir [chosenColor] si es comodín)
/// o robar una carta del mazo (`isDraw == true`).
class BotMove {
  final UnoCard? card;
  final UnoColor? chosenColor;

  const BotMove.draw()
      : card = null,
        chosenColor = null;

  const BotMove.play(UnoCard this.card, {this.chosenColor});

  bool get isDraw => card == null;

  /// Clave canónica de la acción estratégica para agrupar cartas equivalentes en IS-MCTS
  /// sin depender del ID único de cada carta entre determinizaciones.
  String get actionKey {
    final UnoCard? c = card;
    if (c == null) return 'draw';
    if (c.type == UnoType.wild || c.type == UnoType.wildDrawFour) {
      return '${c.type.name}:${chosenColor?.name ?? 'red'}';
    }
    if (c.type == UnoType.number) {
      return '${c.color.name}:number:${c.number ?? 0}';
    }
    return '${c.color.name}:${c.type.name}';
  }

  @override
  String toString() => 'BotMove($actionKey)';
}

/// Decisión completa del bot para su turno actual.
class BotDecision {
  final BotMove move;
  final bool shouldCallUno;
  final bool shouldCatchUno;

  const BotDecision({
    required this.move,
    this.shouldCallUno = false,
    this.shouldCatchUno = false,
  });
}

/// Resumen público de un jugador en la mesa (sin exponer su mano).
class BotPlayerSummary {
  final String id;
  final int seatIndex;
  final int cardCount;
  final bool isBot;

  const BotPlayerSummary({
    required this.id,
    required this.seatIndex,
    required this.cardCount,
    required this.isBot,
  });
}

/// Instantánea inmutable y sin trampas ("zero-cheating") del estado visible para un bot.
///
/// Contiene únicamente la mano propia del bot y la información pública de la mesa.
class BotObservation {
  final String botId;
  final List<UnoCard> botHand;
  final List<BotPlayerSummary> players;
  final int currentTurnIndex;
  final bool isClockwise;
  final UnoCard? topCard;
  final UnoColor activeColor;
  final List<UnoCard> discardPile;
  final int deckCount;
  final int deckCountMultiplier;
  final String? unoVulnerablePlayerId;

  BotObservation({
    required this.botId,
    required List<UnoCard> botHand,
    required List<BotPlayerSummary> players,
    required this.currentTurnIndex,
    required this.isClockwise,
    required this.topCard,
    required this.activeColor,
    required List<UnoCard> discardPile,
    required this.deckCount,
    required this.deckCountMultiplier,
    this.unoVulnerablePlayerId,
  })  : botHand = List<UnoCard>.unmodifiable(botHand),
        players = List<BotPlayerSummary>.unmodifiable(players),
        discardPile = List<UnoCard>.unmodifiable(discardPile);

  /// Construye una observación segura desde [UnoRulesEngine] sin filtrar manos rivales.
  factory BotObservation.fromEngine(UnoRulesEngine engine, String botId) {
    final List<PlayerModel> enginePlayers = engine.players;
    List<UnoCard> ownHand = const <UnoCard>[];
    final List<BotPlayerSummary> summaries = <BotPlayerSummary>[];

    for (final PlayerModel p in enginePlayers) {
      if (p.id == botId) {
        ownHand = List<UnoCard>.of(p.cards);
      }
      summaries.add(
        BotPlayerSummary(
          id: p.id,
          seatIndex: p.seatIndex,
          cardCount: p.cardCount,
          isBot: p.isBot,
        ),
      );
    }

    return BotObservation(
      botId: botId,
      botHand: ownHand,
      players: summaries,
      currentTurnIndex: engine.currentTurnIndex,
      isClockwise: engine.isClockwise,
      topCard: engine.topCard,
      activeColor: engine.activeColor,
      discardPile: engine.discardPile,
      deckCount: engine.deckCount,
      deckCountMultiplier: engine.deckCountMultiplier,
      unoVulnerablePlayerId: engine.unoVulnerablePlayerId,
    );
  }

  /// Índice del bot en [players] (o `0` si no se encuentra).
  int get botIndex {
    for (int i = 0; i < players.length; i++) {
      if (players[i].id == botId) return i;
    }
    return 0;
  }

  /// Índice del jugador desplazado [steps] pasos desde [currentTurnIndex] respetando [isClockwise].
  int playerIndexAtOffset(int steps) {
    final int n = players.length;
    if (n == 0) return 0;
    final int delta = isClockwise ? steps : -steps;
    return ((currentTurnIndex + delta) % n + n) % n;
  }

  /// Resumen público del jugador desplazado [steps] pasos desde [currentTurnIndex].
  BotPlayerSummary playerAtOffset(int steps) => players[playerIndexAtOffset(steps)];

  /// Cartas jugables actualmente en [botHand].
  List<UnoCard> get validCards => botHand
      .where(
        (UnoCard c) => UnoRulesEngine.isCardPlayable(
          c,
          topCard: topCard,
          activeColor: activeColor,
        ),
      )
      .toList(growable: false);
}
