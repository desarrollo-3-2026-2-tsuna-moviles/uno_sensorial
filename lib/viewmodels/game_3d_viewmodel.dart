import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../engine/uno_deck.dart';
import '../engine/uno_rules_engine.dart';
import '../models/card_model.dart';
import '../models/physics_body_model.dart';
import '../models/player_model.dart';
import '../services/mock_physics_service.dart';
import '../services/physics_engine_interface.dart';
import 'acciones_juego_local.dart';

/// ViewModel que unifica el escenario 3D para Solo Mode y Multijugador LAN,
/// conectando el motor de reglas puro [UnoRulesEngine] (RF-09 a RF-14)
/// con la interfaz abstracta del motor de físicas.
class Game3DViewModel extends ChangeNotifier implements AccionesJuegoLocal {
  final PhysicsEngineInterface physicsEngine = MockPhysicsService();
  final UnoRulesEngine _engine = UnoRulesEngine();

  Timer? _physicsLoopTimer;
  Timer? _botTurnTimer;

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

  Game3DViewModel({
    this.botTurnDelay = const Duration(milliseconds: 900),
    this.onGameFinished,
  }) {
    _initPhysics();
    _startPhysicsLoop();
  }

  List<PlayerModel> get players => _engine.players;
  List<UnoCard> get discardPile => _engine.discardPile;
  UnoCard? get topCard => _engine.topCard;
  UnoColor get activeColor => _engine.activeColor;
  int get deckCount => _engine.deckCount;
  int get deckCountMultiplier => _engine.deckCountMultiplier;
  int get currentTurnIndex => _engine.currentTurnIndex;
  int get currentTurnSeatIndex => _engine.currentPlayer?.seatIndex ?? 0;
  PlayerModel? get currentPlayer => _engine.currentPlayer;
  String get localPlayerId => _localPlayerId;
  bool get isLocalPlayerTurn =>
      !_engine.isGameOver && _engine.currentPlayer?.id == _localPlayerId;
  String get statusMessage => _statusMessage;
  bool get isMultiplayer => _isMultiplayer;
  String get difficulty => _difficulty;
  int get botCount => _botCount;

  bool get isGameOver => _engine.isGameOver;
  PlayerModel? get winner => _engine.winner;
  GameResultRecord? get lastGameResult => _engine.lastResult;
  bool get isAwaitingColorSelection => _engine.awaitingColorSelection;

  /// Indica si hay un rival vulnerable por no haber cantado "¡UNO!" (RF-13).
  bool get canCatchOpponentUno {
    final String? vulnerableId = _engine.unoVulnerablePlayerId;
    return !isGameOver && vulnerableId != null && vulnerableId != _localPlayerId;
  }

  String? get unoVulnerablePlayerName {
    final String? vulnerableId = _engine.unoVulnerablePlayerId;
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
    if (!localHand.contains(card)) return;
    _selectedCard = identical(_selectedCard, card) ? null : card;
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

    final MoveResult result = _engine.playCard(_localPlayerId, card);
    _statusMessage = result.message;
    if (result.success) {
      _selectedCard = null;
      _scheduleBotTurnIfNeeded();
    }
    notifyListeners();
    return result.success;
  }

  /// RF-11: elige el color activo después de jugar un Comodín o Comodín +4.
  bool chooseWildColor(UnoColor color) {
    final MoveResult result = _engine.chooseWildColor(color);
    _statusMessage = result.message;
    if (result.success) {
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
    _scheduleBotTurnIfNeeded();
    notifyListeners();
    return true;
  }

  /// RF-13: roba una carta del mazo y pasa el turno.
  bool drawCard() {
    final MoveResult result = _engine.drawCard(_localPlayerId);
    _statusMessage = result.message;
    if (result.success) {
      _selectedCard = null;
      _scheduleBotTurnIfNeeded();
    }
    notifyListeners();
    return result.success;
  }

  /// RF-13 / RF-22: canta "¡UNO!" si las cartas lo permiten.
  @override
  bool callUno() {
    final MoveResult result = _engine.callUno(_localPlayerId);
    _statusMessage = result.message;
    notifyListeners();
    return result.success;
  }

  /// RF-13: atrapa a un rival que quedó con 1 carta sin cantar "¡UNO!" (+2 cartas).
  bool catchOpponentUno() {
    final MoveResult result = _engine.catchUnoFailure(_localPlayerId);
    _statusMessage = result.message;
    notifyListeners();
    return result.success;
  }

  void _resetLocalActionState() {
    _botTurnTimer?.cancel();
    _selectedCard = null;
  }

  /// RF-09: configura una partida en Modo Solo contra [botCount] bots con 7 cartas cada uno.
  void setupSoloGame({
    required int botCount,
    required String difficulty,
    String localPlayerName = 'Tú',
    Random? random,
  }) {
    _resetLocalActionState();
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

    _statusMessage = 'Modo Solo ($botCount Bots - $_difficulty) · Tu turno';
    notifyListeners();
  }

  /// Configura una partida multijugador LAN con los jugadores conectados.
  void setupMultiplayerGame(
    List<PlayerModel> lanPlayers, {
    String? localPlayerId,
    Random? random,
  }) {
    _resetLocalActionState();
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

    _statusMessage = 'Modo Multijugador LAN (${seated.length} Jugadores)';
    notifyListeners();
  }

  /// Ejecuta el turno del bot actual si corresponde (público para pruebas deterministas).
  void executeBotTurn() {
    if (_engine.isGameOver) return;
    final PlayerModel? current = _engine.currentPlayer;
    if (current == null || !current.isBot) return;

    // En dificultad Normal/Difícil, el bot puede atrapar si el humano olvidó cantar UNO.
    if (_difficulty != 'Fácil' &&
        _engine.unoVulnerablePlayerId != null &&
        _engine.unoVulnerablePlayerId != current.id) {
      final MoveResult catchRes = _engine.catchUnoFailure(current.id);
      if (catchRes.success) {
        _statusMessage = catchRes.message;
      }
    }

    final List<UnoCard> valid = _engine.getValidCards(current.id);
    if (valid.isEmpty) {
      final MoveResult drawRes = _engine.drawCard(current.id);
      _statusMessage = drawRes.message;
      _scheduleBotTurnIfNeeded();
      notifyListeners();
      return;
    }

    final UnoCard chosen = _pickBotCard(valid);
    final UnoColor? wildColor =
        (chosen.type == UnoType.wild || chosen.type == UnoType.wildDrawFour)
            ? _pickBestColorForBot(current)
            : null;

    // El bot canta UNO antes de bajar a 1 carta (salvo ocasionalmente en Fácil).
    if (current.cards.length == 2 && (_difficulty != 'Fácil' || _random.nextBool())) {
      _engine.callUno(current.id);
    }

    final MoveResult playRes = _engine.playCard(
      current.id,
      chosen,
      chosenColor: wildColor,
    );
    _statusMessage = playRes.message;
    _scheduleBotTurnIfNeeded();
    notifyListeners();
  }

  UnoCard _pickBotCard(List<UnoCard> valid) {
    if (_difficulty == 'Fácil') {
      return valid[_random.nextInt(valid.length)];
    }
    // Normal / Difícil: prioriza cartas de color sobre comodines; en Difícil prioriza acción/+2/+4.
    final List<UnoCard> nonWild =
        valid.where((UnoCard c) => c.color != UnoColor.wild).toList();
    if (nonWild.isNotEmpty) {
      if (_difficulty == 'Difícil') {
        final List<UnoCard> actions =
            nonWild.where((UnoCard c) => c.type != UnoType.number).toList();
        if (actions.isNotEmpty) return actions.first;
      }
      return nonWild.first;
    }
    return valid.first;
  }

  UnoColor _pickBestColorForBot(PlayerModel bot) {
    final Map<UnoColor, int> counts = <UnoColor, int>{
      for (final UnoColor c in UnoDeck.standardColors) c: 0,
    };
    for (final UnoCard card in bot.cards) {
      if (counts.containsKey(card.color)) {
        counts[card.color] = counts[card.color]! + 1;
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

  void _scheduleBotTurnIfNeeded() {
    _botTurnTimer?.cancel();
    if (_isMultiplayer || _engine.isGameOver) return;
    if (_engine.awaitingReverseConfirmation || _engine.awaitingColorSelection) return;
    final PlayerModel? current = _engine.currentPlayer;
    if (current == null || !current.isBot) return;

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
    _physicsLoopTimer?.cancel();
    physicsEngine.dispose();
    super.dispose();
  }
}
