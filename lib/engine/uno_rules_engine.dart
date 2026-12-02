import 'dart:math';
import '../models/card_model.dart';
import '../models/player_model.dart';
import 'uno_deck.dart';

/// Posición final de un jugador al terminar la partida (RF-14).
class PlayerStanding {
  final String playerId;
  final String playerName;
  final int remainingCards;
  final int position;

  const PlayerStanding({
    required this.playerId,
    required this.playerName,
    required this.remainingCards,
    required this.position,
  });
}

/// Registro de fin de partida enviado al módulo de estadísticas (RF-14 -> RF-05).
class GameResultRecord {
  final String winnerId;
  final String winnerName;
  final String? localPlayerId;
  final bool localPlayerWon;
  final int playerCount;
  final int turnsPlayed;
  final DateTime playedAt;
  final List<PlayerStanding> standings;

  const GameResultRecord({
    required this.winnerId,
    required this.winnerName,
    required this.localPlayerId,
    required this.localPlayerWon,
    required this.playerCount,
    required this.turnsPlayed,
    required this.playedAt,
    required this.standings,
  });
}

/// Resultado estructurado de cualquier acción sobre [UnoRulesEngine].
class MoveResult {
  final bool success;
  final String message;
  final UnoCard? playedCard;
  final UnoColor? activeColor;
  final bool awaitingColorSelection;
  final bool awaitingReverseConfirmation;
  final int cardsDrawn;
  final String? affectedPlayerId;
  final PlayerModel? winner;
  final GameResultRecord? gameResult;

  const MoveResult({
    required this.success,
    required this.message,
    this.playedCard,
    this.activeColor,
    this.awaitingColorSelection = false,
    this.awaitingReverseConfirmation = false,
    this.cardsDrawn = 0,
    this.affectedPlayerId,
    this.winner,
    this.gameResult,
  });
}

/// Motor de reglas de UNO en Dart puro (RF-09 a RF-14).
///
/// No depende de Flutter ni de la capa de UI. Gestiona:
/// - RF-09: generación del mazo de 108 cartas (o múltiplos para N jugadores),
///   barajado, reparto de 7 cartas y primera carta del descarte.
/// - RF-10: validación de jugadas por color, número, símbolo o comodín.
/// - RF-11: cartas de acción (`skip`, `reverse`, `drawTwo`, `wild`, `wildDrawFour`).
/// - RF-12: control de turno actual y sentido de juego (horario / antihorario).
/// - RF-13: robar del mazo, cantar "¡UNO!" y penalización de +2 cartas.
/// - RF-14: detección de ganador, clasificación y registro de fin de partida.
class UnoRulesEngine {
  Random _random = Random();
  final List<PlayerModel> _players = <PlayerModel>[];
  final List<UnoCard> _deck = <UnoCard>[];
  final List<UnoCard> _discardPile = <UnoCard>[];
  final Map<String, bool> _unoCalledByPlayer = <String, bool>{};

  int _deckCountMultiplier = 1;
  UnoColor _activeColor = UnoColor.red;
  int _currentTurnIndex = 0;
  bool _isClockwise = true;
  bool _isGameOver = false;
  PlayerModel? _winner;
  GameResultRecord? _lastResult;
  int _turnsPlayed = 0;

  bool _requireReverseConfirmation = false;
  bool _awaitingReverseConfirmation = false;
  bool _awaitingColorSelection = false;
  String? _pendingWildPlayerId;
  bool _pendingWildDrawFour = false;
  String? _localPlayerId;
  String? _unoVulnerablePlayerId;
  int _reverseCount = 0;
  int _unoCount = 0;

  void Function(GameResultRecord record)? _onGameFinished;

  List<PlayerModel> get players => List<PlayerModel>.unmodifiable(_players);
  int get deckCount => _deck.length;
  int get deckCountMultiplier => _deckCountMultiplier;
  List<UnoCard> get discardPile => List<UnoCard>.unmodifiable(_discardPile);
  UnoCard? get topCard => _discardPile.isNotEmpty ? _discardPile.last : null;
  UnoColor get activeColor => _activeColor;
  int get currentTurnIndex => _currentTurnIndex;
  PlayerModel? get currentPlayer => _players.isNotEmpty ? _players[_currentTurnIndex] : null;
  bool get isClockwise => _isClockwise;
  bool get isGameOver => _isGameOver;
  PlayerModel? get winner => _winner;
  GameResultRecord? get lastResult => _lastResult;
  int get turnsPlayed => _turnsPlayed;
  bool get awaitingReverseConfirmation => _awaitingReverseConfirmation;
  bool get awaitingColorSelection => _awaitingColorSelection;
  String? get pendingWildPlayerId => _pendingWildPlayerId;
  String? get unoVulnerablePlayerId => _unoVulnerablePlayerId;
  int get reverseCount => _reverseCount;
  int get unoCount => _unoCount;

  /// RF-09: inicia una partida nueva generando el/los mazos, repartiendo
  /// [cardsPerPlayer] (7) cartas a cada jugador y volteando la carta inicial.
  void startGame({
    required List<PlayerModel> players,
    int cardsPerPlayer = UnoDeck.defaultCardsPerPlayer,
    Random? random,
    bool requireReverseConfirmation = false,
    String? localPlayerId,
    void Function(GameResultRecord record)? onGameFinished,
  }) {
    if (players.length < 2) {
      throw ArgumentError.value(players.length, 'players', 'Se requieren al menos 2 jugadores para iniciar una partida');
    }

    _random = random ?? Random();
    _requireReverseConfirmation = requireReverseConfirmation;
    _localPlayerId = localPlayerId;
    _onGameFinished = onGameFinished;

    _players
      ..clear()
      ..addAll(players);
    for (final PlayerModel player in _players) {
      player.cards.clear();
    }

    _unoCalledByPlayer.clear();
    _discardPile.clear();
    _currentTurnIndex = 0;
    _isClockwise = true;
    _isGameOver = false;
    _winner = null;
    _lastResult = null;
    _turnsPlayed = 0;
    _awaitingReverseConfirmation = false;
    _awaitingColorSelection = false;
    _pendingWildPlayerId = null;
    _pendingWildDrawFour = false;
    _unoVulnerablePlayerId = null;
    _reverseCount = 0;
    _unoCount = 0;

    _deckCountMultiplier = UnoDeck.requiredDeckCount(
      _players.length,
      cardsPerPlayer: cardsPerPlayer,
    );

    _deck
      ..clear()
      ..addAll(UnoDeck.generate(deckCount: _deckCountMultiplier, random: _random));

    // Reparto de 7 cartas a cada jugador
    for (int round = 0; round < cardsPerPlayer; round++) {
      for (final PlayerModel player in _players) {
        final UnoCard? card = _drawFromDeck();
        if (card != null) {
          player.cards.add(card);
        }
      }
    }

    // Voltear la primera carta del descarte (preferiblemente numérica)
    int initialIndex = _deck.indexWhere((UnoCard c) => c.type == UnoType.number);
    if (initialIndex < 0) {
      initialIndex = _deck.indexWhere((UnoCard c) => c.color != UnoColor.wild);
    }
    if (initialIndex < 0 && _deck.isNotEmpty) {
      initialIndex = _deck.length - 1;
    }

    if (initialIndex >= 0) {
      final UnoCard initialCard = _deck.removeAt(initialIndex);
      _discardPile.add(initialCard);
      _activeColor = initialCard.color == UnoColor.wild ? UnoColor.red : initialCard.color;
    }
  }

  /// RF-10: valida si [card] se puede jugar sobre [topCard] considerando [activeColor].
  static bool isCardPlayable(
    UnoCard card, {
    required UnoCard? topCard,
    UnoColor? activeColor,
  }) {
    if (topCard == null) return true;
    if (card.color == UnoColor.wild ||
        card.type == UnoType.wild ||
        card.type == UnoType.wildDrawFour) {
      return true;
    }

    final UnoColor effectiveColor =
        (activeColor != null && activeColor != UnoColor.wild) ? activeColor : topCard.color;
    if (effectiveColor == UnoColor.wild) return true;
    if (card.color == effectiveColor) return true;
    if (card.type == UnoType.number &&
        topCard.type == UnoType.number &&
        card.number == topCard.number) {
      return true;
    }
    if (card.type != UnoType.number && card.type == topCard.type) return true;
    return false;
  }

  bool isValidPlay(UnoCard card) =>
      isCardPlayable(card, topCard: topCard, activeColor: _activeColor);

  /// Devuelve las cartas jugables actualmente en la mano del jugador [playerId].
  List<UnoCard> getValidCards(String playerId) {
    final PlayerModel? player = _findPlayer(playerId);
    if (player == null) return const <UnoCard>[];
    return player.cards.where(isValidPlay).toList(growable: false);
  }

  /// RF-10 / RF-11 / RF-12 / RF-13 / RF-14: juega [card] del jugador [playerId].
  MoveResult playCard(
    String playerId,
    UnoCard card, {
    UnoColor? chosenColor,
  }) {
    if (_isGameOver) {
      return const MoveResult(success: false, message: 'La partida ya terminó');
    }
    if (_awaitingReverseConfirmation) {
      return const MoveResult(
        success: false,
        message: 'Primero confirma el cambio de sentido (gira el teléfono)',
        awaitingReverseConfirmation: true,
      );
    }
    if (_awaitingColorSelection) {
      return const MoveResult(
        success: false,
        message: 'Primero elige un color para el comodín',
        awaitingColorSelection: true,
      );
    }

    final PlayerModel? current = currentPlayer;
    if (current == null || current.id != playerId) {
      return MoveResult(
        success: false,
        message: current == null ? 'No hay jugadores' : 'No es tu turno (turno de ${current.name})',
      );
    }

    final int cardIdx = current.cards.indexWhere((UnoCard c) => c.id == card.id);
    if (cardIdx < 0) {
      return const MoveResult(success: false, message: 'La carta no está en tu mano');
    }

    final UnoCard actualCard = current.cards[cardIdx];
    if (!isValidPlay(actualCard)) {
      return MoveResult(
        success: false,
        message: 'No puedes jugar ${actualCard.displayLabel} sobre ${topCard?.displayLabel ?? ''}',
      );
    }

    // Si otro jugador estaba vulnerable a UNO, al completarse esta jugada se cierra su ventana.
    if (_unoVulnerablePlayerId != null && _unoVulnerablePlayerId != playerId) {
      _unoVulnerablePlayerId = null;
    }

    current.cards.removeAt(cardIdx);
    _discardPile.add(actualCard);
    _turnsPlayed++;

    // RF-14: comprobar si el jugador se quedó sin cartas -> gana inmediatamente.
    if (current.cards.isEmpty) {
      if (actualCard.color != UnoColor.wild) {
        _activeColor = actualCard.color;
      } else if (chosenColor != null && chosenColor != UnoColor.wild) {
        _activeColor = chosenColor;
      }
      final GameResultRecord record = _finishGame(current);
      return MoveResult(
        success: true,
        message: '¡${current.name} ganó la partida!',
        playedCard: actualCard,
        activeColor: _activeColor,
        winner: current,
        gameResult: record,
      );
    }

    // RF-13: comprobar si queda con 1 carta sin haber cantado UNO.
    if (current.cards.length == 1) {
      final bool alreadyCalled = _unoCalledByPlayer[playerId] == true;
      _unoVulnerablePlayerId = alreadyCalled ? null : playerId;
    } else {
      _unoCalledByPlayer.remove(playerId);
      if (_unoVulnerablePlayerId == playerId) {
        _unoVulnerablePlayerId = null;
      }
    }

    // RF-11 & RF-12: aplicar efectos de la carta y avanzar turnos.
    switch (actualCard.type) {
      case UnoType.number:
        _activeColor = actualCard.color;
        _advanceTurn(steps: 1);
        return MoveResult(
          success: true,
          message: '${current.name} jugó ${actualCard.displayLabel}',
          playedCard: actualCard,
          activeColor: _activeColor,
        );

      case UnoType.skip:
        _activeColor = actualCard.color;
        final PlayerModel skipped = _playerAtOffset(1);
        _advanceTurn(steps: 2);
        return MoveResult(
          success: true,
          message: '${current.name} jugó Salta (${skipped.name} pierde turno)',
          playedCard: actualCard,
          activeColor: _activeColor,
          affectedPlayerId: skipped.id,
        );

      case UnoType.reverse:
        _activeColor = actualCard.color;
        if (_requireReverseConfirmation && playerId == _localPlayerId) {
          _awaitingReverseConfirmation = true;
          return MoveResult(
            success: true,
            message: 'Reversa: gira el teléfono para cambiar el sentido',
            playedCard: actualCard,
            activeColor: _activeColor,
            awaitingReverseConfirmation: true,
          );
        }
        _isClockwise = !_isClockwise;
        _reverseCount++;
        final int steps = _players.length == 2 ? 2 : 1;
        _advanceTurn(steps: steps);
        return MoveResult(
          success: true,
          message: 'Sentido cambiado a ${_isClockwise ? 'horario' : 'antihorario'}',
          playedCard: actualCard,
          activeColor: _activeColor,
        );

      case UnoType.drawTwo:
        _activeColor = actualCard.color;
        final PlayerModel target = _playerAtOffset(1);
        final int drawn = _giveCardsToPlayer(target, 2);
        _advanceTurn(steps: 2);
        return MoveResult(
          success: true,
          message: '${current.name} jugó +2: ${target.name} roba $drawn cartas',
          playedCard: actualCard,
          activeColor: _activeColor,
          cardsDrawn: drawn,
          affectedPlayerId: target.id,
        );

      case UnoType.wild:
        if (chosenColor != null && chosenColor != UnoColor.wild) {
          _activeColor = chosenColor;
          _advanceTurn(steps: 1);
          return MoveResult(
            success: true,
            message: '${current.name} eligió color ${_colorLabel(chosenColor)}',
            playedCard: actualCard,
            activeColor: _activeColor,
          );
        }
        _awaitingColorSelection = true;
        _pendingWildPlayerId = playerId;
        _pendingWildDrawFour = false;
        return MoveResult(
          success: true,
          message: 'Elige el nuevo color',
          playedCard: actualCard,
          activeColor: _activeColor,
          awaitingColorSelection: true,
        );

      case UnoType.wildDrawFour:
        if (chosenColor != null && chosenColor != UnoColor.wild) {
          _activeColor = chosenColor;
          final PlayerModel target = _playerAtOffset(1);
          final int drawn = _giveCardsToPlayer(target, 4);
          _advanceTurn(steps: 2);
          return MoveResult(
            success: true,
            message:
                '${current.name} jugó +4 (${_colorLabel(chosenColor)}): ${target.name} roba $drawn cartas',
            playedCard: actualCard,
            activeColor: _activeColor,
            cardsDrawn: drawn,
            affectedPlayerId: target.id,
          );
        }
        _awaitingColorSelection = true;
        _pendingWildPlayerId = playerId;
        _pendingWildDrawFour = true;
        return MoveResult(
          success: true,
          message: 'Elige el nuevo color para el Comodín +4',
          playedCard: actualCard,
          activeColor: _activeColor,
          awaitingColorSelection: true,
        );
    }
  }

  /// RF-11: selecciona el color activo tras jugar un Comodín o Comodín +4.
  MoveResult chooseWildColor(UnoColor color) {
    if (_isGameOver) {
      return const MoveResult(success: false, message: 'La partida ya terminó');
    }
    if (!_awaitingColorSelection) {
      return const MoveResult(success: false, message: 'No hay un comodín pendiente de color');
    }
    if (color == UnoColor.wild) {
      return const MoveResult(success: false, message: 'Debes elegir un color válido (rojo, azul, verde o amarillo)');
    }

    _activeColor = color;
    final bool isDrawFour = _pendingWildDrawFour;
    _awaitingColorSelection = false;
    _pendingWildPlayerId = null;
    _pendingWildDrawFour = false;

    if (isDrawFour) {
      final PlayerModel target = _playerAtOffset(1);
      final int drawn = _giveCardsToPlayer(target, 4);
      _advanceTurn(steps: 2);
      return MoveResult(
        success: true,
        message: 'Color ${_colorLabel(color)}: ${target.name} roba $drawn cartas',
        activeColor: _activeColor,
        cardsDrawn: drawn,
        affectedPlayerId: target.id,
      );
    }

    _advanceTurn(steps: 1);
    return MoveResult(
      success: true,
      message: 'Color cambiado a ${_colorLabel(color)}',
      activeColor: _activeColor,
    );
  }

  /// RF-21 / RF-11: confirma el cambio de sentido cuando está pendiente tras jugar Reversa.
  MoveResult confirmReverse() {
    if (!_awaitingReverseConfirmation) {
      return const MoveResult(success: false, message: 'No hay Reversa pendiente de confirmación');
    }
    _isClockwise = !_isClockwise;
    _reverseCount++;
    _awaitingReverseConfirmation = false;

    final int steps = _players.length == 2 ? 2 : 1;
    _advanceTurn(steps: steps);

    return MoveResult(
      success: true,
      message: 'Sentido cambiado: ${_isClockwise ? 'horario' : 'antihorario'}',
      activeColor: _activeColor,
    );
  }

  /// RF-13: roba una carta del mazo cuando no se puede o no se quiere jugar, y pasa el turno.
  MoveResult drawCard(String playerId) {
    if (_isGameOver) {
      return const MoveResult(success: false, message: 'La partida ya terminó');
    }
    if (_awaitingReverseConfirmation) {
      return const MoveResult(
        success: false,
        message: 'Primero confirma el cambio de sentido (gira el teléfono)',
        awaitingReverseConfirmation: true,
      );
    }
    if (_awaitingColorSelection) {
      return const MoveResult(
        success: false,
        message: 'Primero elige un color para el comodín',
        awaitingColorSelection: true,
      );
    }

    final PlayerModel? current = currentPlayer;
    if (current == null || current.id != playerId) {
      return MoveResult(
        success: false,
        message: current == null ? 'No hay jugadores' : 'No es tu turno (turno de ${current.name})',
      );
    }

    if (_unoVulnerablePlayerId != null && _unoVulnerablePlayerId != playerId) {
      _unoVulnerablePlayerId = null;
    }

    final UnoCard? card = _drawFromDeck();
    if (card == null) {
      _advanceTurn(steps: 1);
      return const MoveResult(
        success: false,
        message: 'No quedan cartas en el mazo',
      );
    }

    current.cards.add(card);
    _unoCalledByPlayer.remove(playerId);
    if (_unoVulnerablePlayerId == playerId) {
      _unoVulnerablePlayerId = null;
    }
    _turnsPlayed++;
    _advanceTurn(steps: 1);

    return MoveResult(
      success: true,
      message: '${current.name} robó una carta',
      playedCard: card,
      cardsDrawn: 1,
      affectedPlayerId: playerId,
    );
  }

  /// RF-13 / RF-22: indica si [playerId] puede cantar "¡UNO!" en este momento.
  bool canCallUno(String playerId) {
    if (_isGameOver) return false;
    final PlayerModel? player = _findPlayer(playerId);
    if (player == null) return false;
    final int count = player.cards.length;
    if (count == 1) return true;
    if (count == 2 &&
        currentPlayer?.id == playerId &&
        !_awaitingReverseConfirmation &&
        !_awaitingColorSelection) {
      return true;
    }
    return false;
  }

  /// RF-13 / RF-22: canta "¡UNO!" para protegerse de la penalización.
  MoveResult callUno(String playerId) {
    if (!canCallUno(playerId)) {
      return const MoveResult(
        success: false,
        message: 'Solo puedes cantar UNO con 1 carta, o con 2 en tu turno',
      );
    }
    _unoCalledByPlayer[playerId] = true;
    if (_unoVulnerablePlayerId == playerId) {
      _unoVulnerablePlayerId = null;
    }
    _unoCount++;
    final PlayerModel? player = _findPlayer(playerId);
    return MoveResult(
      success: true,
      message: '¡${player?.name ?? 'Jugador'} cantó UNO!',
      affectedPlayerId: playerId,
    );
  }

  /// RF-13: penaliza con 2 cartas al jugador que quedó con 1 carta sin cantar "¡UNO!".
  MoveResult catchUnoFailure(String catcherPlayerId) {
    if (_isGameOver) {
      return const MoveResult(success: false, message: 'La partida ya terminó');
    }
    final String? vulnerableId = _unoVulnerablePlayerId;
    if (vulnerableId == null || vulnerableId == catcherPlayerId) {
      return const MoveResult(
        success: false,
        message: 'No hay ningún jugador vulnerable sin cantar UNO',
      );
    }

    final PlayerModel? target = _findPlayer(vulnerableId);
    if (target == null) {
      _unoVulnerablePlayerId = null;
      return const MoveResult(success: false, message: 'Jugador no encontrado');
    }

    final int drawn = _giveCardsToPlayer(target, 2);
    _unoVulnerablePlayerId = null;
    _unoCalledByPlayer.remove(vulnerableId);

    return MoveResult(
      success: true,
      message: '¡${target.name} olvidó cantar UNO y roba $drawn cartas!',
      cardsDrawn: drawn,
      affectedPlayerId: target.id,
    );
  }

  /// Configura un estado específico del motor para pruebas unitarias deterministas.
  void debugSetState({
    required List<PlayerModel> players,
    required UnoCard topCard,
    UnoColor? activeColor,
    List<UnoCard>? deck,
    int currentTurnIndex = 0,
    bool isClockwise = true,
    bool requireReverseConfirmation = false,
    String? localPlayerId,
    void Function(GameResultRecord record)? onGameFinished,
  }) {
    if (players.length < 2) {
      throw ArgumentError.value(players.length, 'players', 'Se requieren al menos 2 jugadores');
    }
    _players
      ..clear()
      ..addAll(players);
    _discardPile
      ..clear()
      ..add(topCard);
    _activeColor = activeColor ?? (topCard.color == UnoColor.wild ? UnoColor.red : topCard.color);
    _deck
      ..clear()
      ..addAll(deck ?? UnoDeck.generate(deckCount: 1, random: _random));
    _currentTurnIndex = currentTurnIndex % _players.length;
    _isClockwise = isClockwise;
    _isGameOver = false;
    _winner = null;
    _lastResult = null;
    _turnsPlayed = 0;
    _requireReverseConfirmation = requireReverseConfirmation;
    _localPlayerId = localPlayerId;
    _onGameFinished = onGameFinished;
    _awaitingReverseConfirmation = false;
    _awaitingColorSelection = false;
    _pendingWildPlayerId = null;
    _pendingWildDrawFour = false;
    _unoVulnerablePlayerId = null;
    _unoCalledByPlayer.clear();
  }

  UnoCard? _drawFromDeck() {
    if (_deck.isEmpty && _discardPile.length > 1) {
      final UnoCard top = _discardPile.removeLast();
      _deck.addAll(_discardPile);
      _discardPile
        ..clear()
        ..add(top);
      _deck.shuffle(_random);
    }
    return _deck.isEmpty ? null : _deck.removeLast();
  }

  int _giveCardsToPlayer(PlayerModel target, int count) {
    int drawn = 0;
    for (int i = 0; i < count; i++) {
      final UnoCard? card = _drawFromDeck();
      if (card == null) break;
      target.cards.add(card);
      drawn++;
    }
    if (drawn > 0) {
      _unoCalledByPlayer.remove(target.id);
      if (_unoVulnerablePlayerId == target.id) {
        _unoVulnerablePlayerId = null;
      }
    }
    return drawn;
  }

  PlayerModel _playerAtOffset(int steps) {
    final int n = _players.length;
    final int delta = _isClockwise ? steps : -steps;
    final int idx = ((_currentTurnIndex + delta) % n + n) % n;
    return _players[idx];
  }

  void _advanceTurn({int steps = 1}) {
    if (_players.isEmpty) return;
    final int n = _players.length;
    final int delta = _isClockwise ? steps : -steps;
    _currentTurnIndex = ((_currentTurnIndex + delta) % n + n) % n;
  }

  PlayerModel? _findPlayer(String playerId) {
    for (final PlayerModel p in _players) {
      if (p.id == playerId) return p;
    }
    return null;
  }

  GameResultRecord _finishGame(PlayerModel winner) {
    _isGameOver = true;
    _winner = winner;
    _awaitingReverseConfirmation = false;
    _awaitingColorSelection = false;
    _pendingWildPlayerId = null;
    _pendingWildDrawFour = false;
    _unoVulnerablePlayerId = null;
    _unoCalledByPlayer.clear();

    final List<PlayerModel> sorted = List<PlayerModel>.of(_players)
      ..sort((PlayerModel a, PlayerModel b) => a.cardCount.compareTo(b.cardCount));

    final List<PlayerStanding> standings = <PlayerStanding>[
      for (int i = 0; i < sorted.length; i++)
        PlayerStanding(
          playerId: sorted[i].id,
          playerName: sorted[i].name,
          remainingCards: sorted[i].cardCount,
          position: i + 1,
        ),
    ];

    final GameResultRecord record = GameResultRecord(
      winnerId: winner.id,
      winnerName: winner.name,
      localPlayerId: _localPlayerId,
      localPlayerWon: _localPlayerId != null && winner.id == _localPlayerId,
      playerCount: _players.length,
      turnsPlayed: _turnsPlayed,
      playedAt: DateTime.now(),
      standings: standings,
    );
    _lastResult = record;
    _onGameFinished?.call(record);
    return record;
  }

  static String _colorLabel(UnoColor color) {
    switch (color) {
      case UnoColor.red:
        return 'Rojo';
      case UnoColor.blue:
        return 'Azul';
      case UnoColor.green:
        return 'Verde';
      case UnoColor.yellow:
        return 'Amarillo';
      case UnoColor.wild:
        return 'Comodín';
    }
  }
}
