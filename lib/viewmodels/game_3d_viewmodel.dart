import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../engine/bot/uno_belief_tracker.dart';
import '../engine/bot/uno_bot_ai.dart';
import '../engine/bot/uno_bot_models.dart';
import '../engine/uno_deck.dart';
import '../engine/uno_rules_engine.dart';
import '../models/card_model.dart';
import '../models/physics_body_model.dart';
import '../models/player_model.dart';
import '../services/lan_network_service.dart';
import '../services/mock_physics_service.dart';
import '../services/physics_engine_interface.dart';
import 'acciones_juego_local.dart';
import 'lobby_viewmodel.dart';

/// ViewModel que unifica el escenario 3D para Solo Mode y Multijugador LAN,
/// conectando el motor de reglas puro [UnoRulesEngine] (RF-09 a RF-14)
/// con la interfaz abstracta del motor de físicas y [LobbyViewModel] (RF-29).
class Game3DViewModel extends ChangeNotifier implements AccionesJuegoLocal {
  final PhysicsEngineInterface physicsEngine = MockPhysicsService();
  final UnoRulesEngine _engine = UnoRulesEngine();
  final UnoBotAI _botAI = UnoBotAI();
  final UnoBeliefTracker _beliefTracker = UnoBeliefTracker();

  Timer? _physicsLoopTimer;
  Timer? _botTurnTimer;
  LobbyViewModel? _lobbyViewModel;
  StreamSubscription<GameActionMessage>? _gameActionsSub;
  StreamSubscription<GameStateSnapshot>? _gameStatesSub;
  StreamSubscription<DisconnectionEvent>? _disconnectionsSub;

  /// Duración de espera antes de que un bot ejecute su jugada automática.
  Duration botTurnDelay;

  /// Callback opcional invocado al terminar la partida (RF-14 -> RF-05).
  void Function(GameResultRecord record)? onGameFinished;

  bool _isMultiplayer = false;
  int _botCount = 2;
  String _difficulty = 'Normal';
  String _localPlayerId = 'local_player';
  String _statusMessage = 'Escenario 3D Iniciado';
  UnoCard? _selectedCard;
  Random _random = Random();

  // Estado de sincronización multijugador (RF-29)
  int _stateSequence = 0;
  int _lastAppliedSequence = -1;
  UnoCard? _clientPendingWildCard;
  int? _remoteDeckCount;
  String? _remoteUnoVulnerablePlayerId;
  PlayerModel? _remoteWinner;
  GameResultRecord? _remoteGameResult;
  bool _remoteFinishedNotified = false;

  Game3DViewModel({
    this.botTurnDelay = const Duration(milliseconds: 900),
    this.onGameFinished,
  }) {
    _initPhysics();
    _startPhysicsLoop();
  }

  bool get _isRemoteClient =>
      _isMultiplayer && _lobbyViewModel != null && !_lobbyViewModel!.isHost;
  bool get _isAuthoritativeHost =>
      _isMultiplayer && _lobbyViewModel != null && _lobbyViewModel!.isHost;

  bool _isPlayerBot(PlayerModel player) =>
      player.isBot || (_lobbyViewModel?.isBotPlayer(player.id) ?? false);

  List<PlayerModel> get players => _engine.players;
  List<UnoCard> get discardPile => _engine.discardPile;
  UnoCard? get topCard => _engine.topCard;
  UnoColor get activeColor => _engine.activeColor;
  int get deckCount =>
      _isRemoteClient ? (_remoteDeckCount ?? _engine.deckCount) : _engine.deckCount;
  int get deckCountMultiplier => _engine.deckCountMultiplier;
  int get currentTurnIndex => _engine.currentTurnIndex;
  int get currentTurnSeatIndex => _engine.currentPlayer?.seatIndex ?? 0;
  PlayerModel? get currentPlayer => _engine.currentPlayer;
  String get localPlayerId => _localPlayerId;
  bool get isLocalPlayerTurn =>
      !isGameOver && _engine.currentPlayer?.id == _localPlayerId;
  String get statusMessage => _statusMessage;
  bool get isMultiplayer => _isMultiplayer;
  String get difficulty => _difficulty;
  int get botCount => _botCount;

  bool get isGameOver => _isRemoteClient ? _remoteWinner != null : _engine.isGameOver;
  PlayerModel? get winner => _isRemoteClient ? _remoteWinner : _engine.winner;
  GameResultRecord? get lastGameResult =>
      _isRemoteClient ? _remoteGameResult : _engine.lastResult;
  bool get isAwaitingColorSelection =>
      _isRemoteClient ? _clientPendingWildCard != null : _engine.awaitingColorSelection;

  /// Indica si hay un rival vulnerable por no haber cantado "¡UNO!" (RF-13).
  bool get canCatchOpponentUno {
    final String? vulnerableId =
        _isRemoteClient ? _remoteUnoVulnerablePlayerId : _engine.unoVulnerablePlayerId;
    return !isGameOver && vulnerableId != null && vulnerableId != _localPlayerId;
  }

  String? get unoVulnerablePlayerName {
    final String? vulnerableId =
        _isRemoteClient ? _remoteUnoVulnerablePlayerId : _engine.unoVulnerablePlayerId;
    if (vulnerableId == null) return null;
    for (final PlayerModel p in _engine.players) {
      if (p.id == vulnerableId) return p.name;
    }
    return null;
  }

  /// Mano del jugador local (el primero de la lista de jugadores).
  List<UnoCard> get localHand {
    for (final PlayerModel p in _engine.players) {
      if (p.id == _localPlayerId) return p.cards;
    }
    return _engine.players.isEmpty ? const <UnoCard>[] : _engine.players.first.cards;
  }

  @override
  UnoCard? get selectedCard => _selectedCard;
  @override
  bool get isClockwise => _engine.isClockwise;
  @override
  bool get isAwaitingReverseConfirmation => _engine.awaitingReverseConfirmation;
  @override
  int get reverseCount => _engine.reverseCount;
  @override
  int get unoCount => _engine.unoCount;

  /// RF-13 / RF-22: se puede cantar UNO con 1 carta, o con 2 en tu turno.
  @override
  bool get canCallUno => _engine.canCallUno(_localPlayerId);

  /// RF-10: si la carta se puede jugar sobre la carta superior y color activo.
  bool isValidPlay(UnoCard card) => _engine.isValidPlay(card);

  /// Selecciona (o deselecciona) una carta de la mano local.
  void selectCard(UnoCard card) {
    final int idx = localHand.indexWhere((UnoCard c) => c.id == card.id);
    if (idx < 0) return;
    final UnoCard actual = localHand[idx];
    _selectedCard = _selectedCard?.id == actual.id ? null : actual;
    _statusMessage = _selectedCard == null
        ? 'Carta deseleccionada'
        : 'Seleccionada ${_selectedCard!.displayLabel}: lánzala con un gesto o con "Lanzar Carta"';
    notifyListeners();
  }

  /// RF-10 / RF-11 / RF-20 / RF-24: juega la carta seleccionada.
  @override
  bool playSelectedCard() {
    final UnoCard? card = _selectedCard;
    if (card == null) {
      _statusMessage = 'Selecciona una carta antes de lanzarla';
      notifyListeners();
      return false;
    }

    if (_isRemoteClient) {
      if (!isLocalPlayerTurn) {
        _statusMessage = 'No es tu turno (turno de ${currentPlayer?.name ?? '...'})';
        notifyListeners();
        return false;
      }
      if (!isValidPlay(card)) {
        _statusMessage = 'No puedes jugar ${card.displayLabel} sobre ${topCard?.displayLabel ?? ''}';
        notifyListeners();
        return false;
      }
      if ((card.type == UnoType.wild || card.type == UnoType.wildDrawFour) &&
          localHand.length > 1) {
        _clientPendingWildCard = card;
        _selectedCard = null;
        _statusMessage = 'Elige el nuevo color';
        notifyListeners();
        return true;
      }
      _lobbyViewModel!.sendGameAction(
        'jugar_carta',
        payload: <String, dynamic>{'cardId': card.id},
      );
      _selectedCard = null;
      _statusMessage = 'Enviando jugada...';
      notifyListeners();
      return true;
    }

    final MoveResult result = _engine.playCard(_localPlayerId, card);
    _statusMessage = result.message;
    if (result.success) {
      _selectedCard = null;
      _beliefTracker.recordPlay(
        playerId: _localPlayerId,
        card: card,
        chosenWildColor: result.awaitingColorSelection ? null : result.activeColor,
      );
      if (result.cardsDrawn > 0 && result.affectedPlayerId != null) {
        _beliefTracker.recordPenaltyDraw(
          playerId: result.affectedPlayerId!,
          count: result.cardsDrawn,
        );
      }
      if (_isAuthoritativeHost) {
        _broadcastMultiplayerState();
      }
      _scheduleBotTurnIfNeeded();
    }
    notifyListeners();
    return result.success;
  }

  /// RF-11: elige el color activo después de jugar un Comodín o Comodín +4.
  bool chooseWildColor(UnoColor color) {
    if (_isRemoteClient) {
      final UnoCard? pending = _clientPendingWildCard;
      if (pending == null || color == UnoColor.wild) return false;
      _clientPendingWildCard = null;
      _lobbyViewModel!.sendGameAction(
        'jugar_carta',
        payload: <String, dynamic>{'cardId': pending.id, 'color': color.name},
      );
      _statusMessage = 'Enviando jugada...';
      notifyListeners();
      return true;
    }

    final String? wildActorId = _engine.pendingWildPlayerId;
    final UnoCard? wildTop = _engine.topCard;
    final MoveResult result = _engine.chooseWildColor(color);
    _statusMessage = result.message;
    if (result.success) {
      if (wildActorId != null && wildTop != null) {
        _beliefTracker.recordPlay(
          playerId: wildActorId,
          card: wildTop,
          chosenWildColor: color,
        );
      }
      if (result.cardsDrawn > 0 && result.affectedPlayerId != null) {
        _beliefTracker.recordPenaltyDraw(
          playerId: result.affectedPlayerId!,
          count: result.cardsDrawn,
        );
      }
      if (_isAuthoritativeHost) {
        _broadcastMultiplayerState();
      }
      _scheduleBotTurnIfNeeded();
    }
    notifyListeners();
    return result.success;
  }

  /// RF-21: confirma el cambio de sentido tras jugar una Reversa.
  @override
  bool confirmReverse() {
    final MoveResult result = _engine.confirmReverse();
    if (!result.success) return false;
    _statusMessage = result.message;
    if (_isAuthoritativeHost) {
      _broadcastMultiplayerState();
    }
    _scheduleBotTurnIfNeeded();
    notifyListeners();
    return true;
  }

  /// RF-13: roba una carta del mazo y pasa el turno.
  bool drawCard() {
    if (_isRemoteClient) {
      if (!isLocalPlayerTurn) {
        _statusMessage = 'No es tu turno (turno de ${currentPlayer?.name ?? '...'})';
        notifyListeners();
        return false;
      }
      _lobbyViewModel!.sendGameAction('robar_carta');
      _selectedCard = null;
      _statusMessage = 'Robando carta...';
      notifyListeners();
      return true;
    }

    final UnoColor prevColor = _engine.activeColor;
    final UnoCard? prevTop = _engine.topCard;
    final MoveResult result = _engine.drawCard(_localPlayerId);
    _statusMessage = result.message;
    if (result.success) {
      _selectedCard = null;
      _beliefTracker.recordDraw(
        playerId: _localPlayerId,
        activeColor: prevColor,
        topCard: prevTop,
      );
      if (_isAuthoritativeHost) {
        _broadcastMultiplayerState();
      }
      _scheduleBotTurnIfNeeded();
    }
    notifyListeners();
    return result.success;
  }

  /// RF-13 / RF-22: canta "¡UNO!" si las cartas lo permiten.
  @override
  bool callUno() {
    if (_isRemoteClient) {
      if (!canCallUno) {
        _statusMessage = 'Solo puedes cantar UNO con 1 carta, o con 2 en tu turno';
        notifyListeners();
        return false;
      }
      _lobbyViewModel!.sendGameAction('cantar_uno');
      _statusMessage = '¡UNO!';
      notifyListeners();
      return true;
    }

    final MoveResult result = _engine.callUno(_localPlayerId);
    _statusMessage = result.message;
    if (result.success && _isAuthoritativeHost) {
      _broadcastMultiplayerState();
    }
    notifyListeners();
    return result.success;
  }

  /// RF-13: atrapa a un rival que quedó con 1 carta sin cantar "¡UNO!" (+2 cartas).
  bool catchOpponentUno() {
    if (_isRemoteClient) {
      if (!canCatchOpponentUno) return false;
      _lobbyViewModel!.sendGameAction('atrapar_uno');
      notifyListeners();
      return true;
    }

    final MoveResult result = _engine.catchUnoFailure(_localPlayerId);
    _statusMessage = result.message;
    if (result.success && _isAuthoritativeHost) {
      _broadcastMultiplayerState();
    }
    notifyListeners();
    return result.success;
  }

  void _resetLocalActionState() {
    _botTurnTimer?.cancel();
    _gameActionsSub?.cancel();
    _gameActionsSub = null;
    _gameStatesSub?.cancel();
    _gameStatesSub = null;
    _disconnectionsSub?.cancel();
    _disconnectionsSub = null;
    _selectedCard = null;
    _clientPendingWildCard = null;
    _remoteDeckCount = null;
    _remoteUnoVulnerablePlayerId = null;
    _remoteWinner = null;
    _remoteGameResult = null;
    _remoteFinishedNotified = false;
    _lastAppliedSequence = -1;
    _stateSequence = 0;
  }

  /// RF-09: configura una partida en Modo Solo contra [botCount] bots con 7 cartas cada uno.
  void setupSoloGame({
    required int botCount,
    required String difficulty,
    String localPlayerName = 'Tú',
    Random? random,
  }) {
    _resetLocalActionState();
    _lobbyViewModel = null;
    _random = random ?? Random();
    _isMultiplayer = false;
    _botCount = botCount;
    _difficulty = difficulty;
    _localPlayerId = 'local_player';

    final List<PlayerModel> tablePlayers = <PlayerModel>[
      PlayerModel(
        id: _localPlayerId,
        name: localPlayerName,
        seatIndex: 0,
      ),
      for (int i = 1; i <= _botCount; i++)
        PlayerModel(
          id: 'bot_$i',
          name: 'Bot $i ($_difficulty)',
          seatIndex: i,
          isBot: true,
        ),
    ];

    _engine.startGame(
      players: tablePlayers,
      random: _random,
      requireReverseConfirmation: true,
      localPlayerId: _localPlayerId,
      onGameFinished: _handleGameFinished,
    );
    _beliefTracker.reset(
      playerIds: tablePlayers.map((PlayerModel p) => p.id).toList(),
    );

    _statusMessage = 'Modo Solo ($botCount Bots - $_difficulty) · Tu turno';
    notifyListeners();
  }

  /// Configura una partida multijugador LAN con los jugadores conectados.
  /// Cuando se pasa [lobbyViewModel], activa la sincronización autoritativa (RF-29).
  void setupMultiplayerGame(
    List<PlayerModel> lanPlayers, {
    String? localPlayerId,
    LobbyViewModel? lobbyViewModel,
    Random? random,
  }) {
    _resetLocalActionState();
    _lobbyViewModel = lobbyViewModel;
    _random = random ?? Random();
    _isMultiplayer = true;

    if (lanPlayers.length < 2) {
      setupSoloGame(botCount: 1, difficulty: 'Normal', random: _random);
      _isMultiplayer = true;
      _statusMessage = 'Modo Multijugador LAN (${_engine.players.length} Jugadores)';
      notifyListeners();
      return;
    }

    final List<PlayerModel> ordenados = List<PlayerModel>.from(lanPlayers)
      ..sort((PlayerModel a, PlayerModel b) => a.seatIndex.compareTo(b.seatIndex));
    int localIdx = localPlayerId == null
        ? 0
        : ordenados.indexWhere((PlayerModel p) => p.id == localPlayerId);
    if (localIdx < 0) localIdx = 0;

    final List<PlayerModel> seated = <PlayerModel>[];
    for (int offset = 0; offset < ordenados.length; offset++) {
      final PlayerModel p = ordenados[(localIdx + offset) % ordenados.length];
      seated.add(PlayerModel(
        id: p.id,
        name: p.name,
        seatIndex: p.seatIndex,
        isReady: p.isReady,
        cards: List<UnoCard>.from(p.cards),
        rotation: p.rotation,
        isBot: p.isBot,
      ));
    }

    _localPlayerId = seated.first.id;
    final bool hasPredealtCards = seated.any((PlayerModel p) => p.cards.isNotEmpty);

    if (hasPredealtCards) {
      final List<UnoCard> deck = UnoDeck.generate(
        deckCount: UnoDeck.requiredDeckCount(seated.length),
        random: _random,
      );
      final int numIdx = deck.indexWhere((UnoCard c) => c.type == UnoType.number);
      final UnoCard initialTop = numIdx >= 0 ? deck.removeAt(numIdx) : deck.removeLast();
      _engine.debugSetState(
        players: seated,
        topCard: initialTop,
        activeColor: initialTop.color == UnoColor.wild ? UnoColor.red : initialTop.color,
        deck: deck,
        requireReverseConfirmation: true,
        localPlayerId: _localPlayerId,
        onGameFinished: _handleGameFinished,
      );
    } else {
      _engine.startGame(
        players: seated,
        random: _random,
        requireReverseConfirmation: true,
        localPlayerId: _localPlayerId,
        onGameFinished: _handleGameFinished,
      );
    }

    _beliefTracker.reset(
      playerIds: seated.map((PlayerModel p) => p.id).toList(),
    );

    if (lobbyViewModel != null) {
      if (lobbyViewModel.isHost) {
        _gameActionsSub = lobbyViewModel.gameActions.listen(_handleHostGameAction);
        _disconnectionsSub = lobbyViewModel.disconnections.listen((DisconnectionEvent event) {
          if (event.replacedByBot) {
            _scheduleBotTurnIfNeeded();
          }
        });
        _broadcastMultiplayerState();
        _scheduleBotTurnIfNeeded();
      } else {
        _gameStatesSub = lobbyViewModel.gameStates.listen(_applyRemoteGameState);
        final GameStateSnapshot? existing = lobbyViewModel.latestGameState;
        if (existing != null) {
          _applyRemoteGameState(existing);
        }
      }
    }

    _statusMessage = 'Modo Multijugador LAN (${seated.length} Jugadores)';
    notifyListeners();
  }

  void _broadcastMultiplayerState() {
    final LobbyViewModel? lobby = _lobbyViewModel;
    if (lobby == null || !lobby.isHost) return;

    final UnoCard? top = _engine.topCard;
    final Map<String, dynamic>? topJson = top?.toJson();
    if (topJson != null && top!.color == UnoColor.wild) {
      topJson['chosenColor'] = _engine.activeColor.name;
    }

    final Map<String, int> cardCounts = <String, int>{
      for (final PlayerModel p in _engine.players) p.id: p.cardCount,
    };
    final Map<String, List<Map<String, dynamic>>> handsByPlayerId =
        <String, List<Map<String, dynamic>>>{
      for (final PlayerModel p in _engine.players)
        p.id: p.cards.map((UnoCard c) => c.toJson()).toList(),
    };

    final GameStateSnapshot snapshot = GameStateSnapshot(
      hand: const <Map<String, dynamic>>[],
      cardCounts: cardCounts,
      topCard: topJson,
      currentTurnSeat: currentTurnSeatIndex,
      direction: _engine.isClockwise ? 1 : -1,
      winnerId: _engine.winner?.id,
      sequence: ++_stateSequence,
      activeColor: _engine.activeColor.name,
      deckCount: _engine.deckCount,
      unoVulnerablePlayerId: _engine.unoVulnerablePlayerId,
      statusMessage: _statusMessage,
    );

    lobby.broadcastGameState(snapshot, handsByPlayerId: handsByPlayerId);
  }

  void _handleHostGameAction(GameActionMessage action) {
    if (!_isAuthoritativeHost || _engine.isGameOver) return;
    // Las acciones del host ya se aplican directamente desde playSelectedCard/drawCard/callUno.
    if (action.playerId == _localPlayerId) return;

    PlayerModel? actor;
    for (final PlayerModel p in _engine.players) {
      if (p.id == action.playerId) {
        actor = p;
        break;
      }
    }
    if (actor == null) return;

    switch (action.type) {
      case 'jugar_carta':
        final Object? rawCardId = action.payload['cardId'];
        if (rawCardId is! String) return;
        UnoCard? card;
        for (final UnoCard c in actor.cards) {
          if (c.id == rawCardId) {
            card = c;
            break;
          }
        }
        if (card == null) return;
        final UnoColor? chosenColor = _parseUnoColor(
          action.payload['color'] ?? action.payload['chosenColor'],
        );
        final MoveResult res = _engine.playCard(
          action.playerId,
          card,
          chosenColor: chosenColor,
        );
        if (!res.success) return;
        _beliefTracker.recordPlay(
          playerId: action.playerId,
          card: card,
          chosenWildColor: res.awaitingColorSelection ? null : res.activeColor,
        );
        if (res.cardsDrawn > 0 && res.affectedPlayerId != null) {
          _beliefTracker.recordPenaltyDraw(
            playerId: res.affectedPlayerId!,
            count: res.cardsDrawn,
          );
        }
        _statusMessage = res.message;
        _broadcastMultiplayerState();
        _scheduleBotTurnIfNeeded();
        notifyListeners();
        break;

      case 'robar_carta':
        final UnoColor prevColor = _engine.activeColor;
        final UnoCard? prevTop = _engine.topCard;
        final MoveResult res = _engine.drawCard(action.playerId);
        if (!res.success) return;
        _beliefTracker.recordDraw(
          playerId: action.playerId,
          activeColor: prevColor,
          topCard: prevTop,
        );
        _statusMessage = res.message;
        _broadcastMultiplayerState();
        _scheduleBotTurnIfNeeded();
        notifyListeners();
        break;

      case 'cantar_uno':
        final MoveResult res = _engine.callUno(action.playerId);
        if (!res.success) return;
        _statusMessage = res.message;
        _broadcastMultiplayerState();
        notifyListeners();
        break;

      case 'atrapar_uno':
        final MoveResult res = _engine.catchUnoFailure(action.playerId);
        if (!res.success) return;
        if (res.cardsDrawn > 0 && res.affectedPlayerId != null) {
          _beliefTracker.recordPenaltyDraw(
            playerId: res.affectedPlayerId!,
            count: res.cardsDrawn,
          );
        }
        _statusMessage = res.message;
        _broadcastMultiplayerState();
        notifyListeners();
        break;
    }
  }

  void _applyRemoteGameState(GameStateSnapshot snapshot) {
    if (snapshot.sequence < _lastAppliedSequence) return;
    _lastAppliedSequence = snapshot.sequence;

    final List<UnoCard> localCards = snapshot.hand.map(UnoCard.fromJson).toList();
    final List<PlayerModel> updatedPlayers = <PlayerModel>[];
    for (final PlayerModel p in _engine.players) {
      final List<UnoCard> cards = p.id == _localPlayerId
          ? localCards
          : List<UnoCard>.generate(
              snapshot.cardCounts[p.id] ?? p.cardCount,
              (int i) => UnoCard(
                id: 'remote_${p.id}_$i',
                color: UnoColor.red,
                type: UnoType.number,
                number: 0,
              ),
            );
      updatedPlayers.add(PlayerModel(
        id: p.id,
        name: p.name,
        seatIndex: p.seatIndex,
        cards: cards,
        isReady: p.isReady,
        rotation: p.rotation,
        isBot: _lobbyViewModel?.isBotPlayer(p.id) ?? p.isBot,
      ));
    }

    final Map<String, dynamic>? topJson = snapshot.topCard;
    final UnoCard parsedTop = topJson != null
        ? UnoCard.fromJson(topJson)
        : (_engine.topCard ??
            const UnoCard(id: 'initial', color: UnoColor.red, type: UnoType.number, number: 0));

    final UnoColor parsedActiveColor =
        _parseUnoColor(snapshot.activeColor ?? topJson?['chosenColor']) ??
            (parsedTop.color == UnoColor.wild ? UnoColor.red : parsedTop.color);

    int turnIdx = updatedPlayers.indexWhere(
      (PlayerModel p) => p.seatIndex == snapshot.currentTurnSeat,
    );
    if (turnIdx < 0) turnIdx = 0;

    _engine.debugSetState(
      players: updatedPlayers,
      topCard: parsedTop,
      activeColor: parsedActiveColor,
      currentTurnIndex: turnIdx,
      isClockwise: snapshot.direction >= 0,
      requireReverseConfirmation: false,
      localPlayerId: _localPlayerId,
    );

    _remoteDeckCount = snapshot.deckCount;
    _remoteUnoVulnerablePlayerId = snapshot.unoVulnerablePlayerId;
    if (snapshot.statusMessage != null) {
      _statusMessage = snapshot.statusMessage!;
    }

    if (_selectedCard != null && !localCards.any((UnoCard c) => c.id == _selectedCard!.id)) {
      _selectedCard = null;
    }
    if (_clientPendingWildCard != null &&
        !localCards.any((UnoCard c) => c.id == _clientPendingWildCard!.id)) {
      _clientPendingWildCard = null;
    }

    if (snapshot.winnerId != null) {
      PlayerModel? w;
      for (final PlayerModel p in updatedPlayers) {
        if (p.id == snapshot.winnerId) {
          w = p;
          break;
        }
      }
      if (w != null) {
        _remoteWinner = w;
        final List<PlayerModel> sorted = List<PlayerModel>.of(updatedPlayers)
          ..sort((PlayerModel a, PlayerModel b) => a.cardCount.compareTo(b.cardCount));
        _remoteGameResult = GameResultRecord(
          winnerId: w.id,
          winnerName: w.name,
          localPlayerId: _localPlayerId,
          localPlayerWon: w.id == _localPlayerId,
          playerCount: updatedPlayers.length,
          turnsPlayed: snapshot.sequence,
          playedAt: DateTime.now(),
          standings: <PlayerStanding>[
            for (int i = 0; i < sorted.length; i++)
              PlayerStanding(
                playerId: sorted[i].id,
                playerName: sorted[i].name,
                remainingCards: sorted[i].cardCount,
                position: i + 1,
              ),
          ],
        );
        if (!_remoteFinishedNotified) {
          _remoteFinishedNotified = true;
          onGameFinished?.call(_remoteGameResult!);
        }
      }
    }

    notifyListeners();
  }

  static UnoColor? _parseUnoColor(Object? raw) {
    if (raw is! String) return null;
    for (final UnoColor c in UnoColor.values) {
      if (c.name == raw && c != UnoColor.wild) return c;
    }
    return null;
  }

  /// Ejecuta el turno del bot actual si corresponde (público para pruebas deterministas).
  void executeBotTurn() {
    if (_isRemoteClient || _engine.isGameOver) return;
    final PlayerModel? current = _engine.currentPlayer;
    if (current == null || !_isPlayerBot(current)) return;

    final BotObservation obs = BotObservation.fromEngine(_engine, current.id);
    final UnoBotDifficulty botDifficulty = _isMultiplayer
        ? UnoBotDifficulty.normal
        : UnoBotDifficulty.fromLabel(_difficulty);

    final BotDecision decision = _botAI.chooseDecision(
      obs,
      difficulty: botDifficulty,
      belief: _beliefTracker,
      random: _random,
    );

    if (decision.shouldCatchUno) {
      final MoveResult catchRes = _engine.catchUnoFailure(current.id);
      if (catchRes.success) {
        if (catchRes.cardsDrawn > 0 && catchRes.affectedPlayerId != null) {
          _beliefTracker.recordPenaltyDraw(
            playerId: catchRes.affectedPlayerId!,
            count: catchRes.cardsDrawn,
          );
        }
        _statusMessage = catchRes.message;
      }
    }

    if (decision.move.isDraw) {
      final UnoColor prevColor = _engine.activeColor;
      final UnoCard? prevTop = _engine.topCard;
      final MoveResult drawRes = _engine.drawCard(current.id);
      if (drawRes.success) {
        _beliefTracker.recordDraw(
          playerId: current.id,
          activeColor: prevColor,
          topCard: prevTop,
        );
      }
      _statusMessage = drawRes.message;
    } else {
      final UnoCard chosen = decision.move.card!;
      if (decision.shouldCallUno) {
        _engine.callUno(current.id);
      }
      final MoveResult playRes = _engine.playCard(
        current.id,
        chosen,
        chosenColor: decision.move.chosenColor,
      );
      if (playRes.success) {
        _beliefTracker.recordPlay(
          playerId: current.id,
          card: chosen,
          chosenWildColor: decision.move.chosenColor,
        );
        if (playRes.cardsDrawn > 0 && playRes.affectedPlayerId != null) {
          _beliefTracker.recordPenaltyDraw(
            playerId: playRes.affectedPlayerId!,
            count: playRes.cardsDrawn,
          );
        }
      }
      _statusMessage = playRes.message;
    }

    if (_isAuthoritativeHost) {
      _broadcastMultiplayerState();
    }
    _scheduleBotTurnIfNeeded();
    notifyListeners();
  }

  void _scheduleBotTurnIfNeeded() {
    _botTurnTimer?.cancel();
    if (_isRemoteClient || _engine.isGameOver) return;
    if (_isMultiplayer && !_isAuthoritativeHost) return;
    if (_engine.awaitingReverseConfirmation || _engine.awaitingColorSelection) return;
    final PlayerModel? current = _engine.currentPlayer;
    if (current == null || !_isPlayerBot(current)) return;

    _botTurnTimer = Timer(botTurnDelay, executeBotTurn);
  }

  void _handleGameFinished(GameResultRecord record) {
    _botTurnTimer?.cancel();
    onGameFinished?.call(record);
  }

  /// Solo para tests: fija jugadores, carta superior y mazo de forma determinista.
  @visibleForTesting
  void debugSetState({
    required List<PlayerModel> players,
    required UnoCard topCard,
    UnoColor? activeColor,
    List<UnoCard>? deck,
    int currentTurnIndex = 0,
    bool isClockwise = true,
    String? localPlayerId,
  }) {
    _resetLocalActionState();
    _localPlayerId = localPlayerId ?? players.first.id;
    _engine.debugSetState(
      players: players,
      topCard: topCard,
      activeColor: activeColor,
      deck: deck,
      currentTurnIndex: currentTurnIndex,
      isClockwise: isClockwise,
      requireReverseConfirmation: true,
      localPlayerId: _localPlayerId,
      onGameFinished: _handleGameFinished,
    );
    _beliefTracker.reset(
      playerIds: players.map((PlayerModel p) => p.id).toList(),
    );
    notifyListeners();
  }

  void _initPhysics() {
    physicsEngine.addBody(PhysicsBodyModel(
      id: 'table',
      position: vmath.Vector3(0, 0, 0),
    ));
    physicsEngine.addBody(PhysicsBodyModel(
      id: 'deck',
      position: vmath.Vector3(-0.5, 0, 0),
    ));
    physicsEngine.addBody(PhysicsBodyModel(
      id: 'discard',
      position: vmath.Vector3(0.5, 0, 0),
    ));
  }

  void _startPhysicsLoop() {
    _physicsLoopTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      physicsEngine.stepSimulation(0.016);
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _botTurnTimer?.cancel();
    _gameActionsSub?.cancel();
    _gameStatesSub?.cancel();
    _disconnectionsSub?.cancel();
    _physicsLoopTimer?.cancel();
    physicsEngine.dispose();
    super.dispose();
  }
}
