import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../models/card_model.dart';
import '../models/physics_body_model.dart';
import '../models/player_model.dart';
import '../services/mock_physics_service.dart';
import '../services/physics_engine_interface.dart';
import 'acciones_juego_local.dart';

/// ViewModel que unifica el escenario 3D para Solo Mode y Multijugador LAN,
/// alimentándose de la interfaz abstracta del motor de físicas.
class Game3DViewModel extends ChangeNotifier implements AccionesJuegoLocal {
  final PhysicsEngineInterface physicsEngine = MockPhysicsService();
  Timer? _physicsLoopTimer;

  bool _isMultiplayer = false;
  int _botCount = 2;
  String _difficulty = 'Normal';

  final List<PlayerModel> _players = <PlayerModel>[];
  final List<UnoCard> _discardPile = <UnoCard>[];
  final int _currentTurnIndex = 0;
  String _statusMessage = 'Escenario 3D Iniciado';

  // Acciones del jugador local (RF-20 a RF-24)
  UnoCard? _selectedCard;
  bool _isClockwise = true;
  bool _awaitingReverseConfirmation = false;
  int _reverseCount = 0;
  int _unoCount = 0;

  List<PlayerModel> get players => List<PlayerModel>.unmodifiable(_players);
  List<UnoCard> get discardPile => List<UnoCard>.unmodifiable(_discardPile);
  UnoCard? get topCard => _discardPile.isNotEmpty ? _discardPile.last : null;
  int get currentTurnIndex => _currentTurnIndex;
  String get statusMessage => _statusMessage;
  bool get isMultiplayer => _isMultiplayer;

  /// Mano del jugador local (el primero de la lista de jugadores).
  List<UnoCard> get localHand => _players.isEmpty ? const <UnoCard>[] : _players.first.cards;

  @override
  UnoCard? get selectedCard => _selectedCard;
  @override
  bool get isClockwise => _isClockwise;
  @override
  bool get isAwaitingReverseConfirmation => _awaitingReverseConfirmation;
  @override
  int get reverseCount => _reverseCount;
  @override
  int get unoCount => _unoCount;

  /// RF-22: se puede cantar UNO con 1 carta, o con 2 cuando estás por jugar una.
  @override
  bool get canCallUno {
    final int count = localHand.length;
    return count == 1 || (count == 2 && !_awaitingReverseConfirmation);
  }

  /// RF-10: si la carta se puede jugar sobre la carta superior.
  bool isValidPlay(UnoCard card) => esJugadaValida(card, topCard);

  /// Selecciona (o deselecciona) una carta de la mano local.
  void selectCard(UnoCard card) {
    if (!localHand.contains(card)) return;
    _selectedCard = identical(_selectedCard, card) ? null : card;
    _statusMessage = _selectedCard == null
        ? 'Carta deseleccionada'
        : 'Seleccionada ${_selectedCard!.displayLabel}: lánzala con un gesto o con "Lanzar Carta"';
    notifyListeners();
  }

  /// RF-20 / RF-24: juega la carta seleccionada aplicando la validación de RF-10.
  @override
  bool playSelectedCard() {
    final UnoCard? card = _selectedCard;
    bool played = false;

    if (_awaitingReverseConfirmation) {
      _statusMessage = 'Primero confirma el cambio de sentido (gira el teléfono)';
    } else if (card == null) {
      _statusMessage = 'Selecciona una carta antes de lanzarla';
    } else if (!isValidPlay(card)) {
      _statusMessage = 'No puedes jugar ${card.displayLabel} sobre ${topCard?.displayLabel}';
    } else {
      _players.first.cards.remove(card);
      _discardPile.add(card);
      _selectedCard = null;
      _statusMessage = 'Jugaste ${card.displayLabel}';
      if (card.type == UnoType.reverse) {
        _awaitingReverseConfirmation = true;
        _statusMessage = 'Reversa: gira el teléfono para cambiar el sentido';
      }
      played = true;
    }

    notifyListeners();
    return played;
  }

  /// RF-21: confirma el cambio de sentido tras jugar una Reversa.
  @override
  bool confirmReverse() {
    if (!_awaitingReverseConfirmation) return false;
    _isClockwise = !_isClockwise;
    _awaitingReverseConfirmation = false;
    _reverseCount++;
    _statusMessage = 'Sentido cambiado: ${_isClockwise ? 'horario' : 'antihorario'}';
    notifyListeners();
    return true;
  }

  /// RF-22: canta "¡UNO!" si las cartas lo permiten.
  @override
  bool callUno() {
    if (!canCallUno) {
      _statusMessage = 'Solo puedes cantar UNO con 1 carta, o con 2 en tu turno';
      notifyListeners();
      return false;
    }
    _unoCount++;
    _statusMessage = '¡Tú gritaste UNO! 🃏';
    notifyListeners();
    return true;
  }

  Game3DViewModel() {
    _initPhysics();
    _startPhysicsLoop();
  }

  void _resetLocalActionState() {
    _selectedCard = null;
    _isClockwise = true;
    _awaitingReverseConfirmation = false;
    _reverseCount = 0;
    _unoCount = 0;
  }

  List<UnoCard> _manoInicialPrueba() => <UnoCard>[
        const UnoCard(id: 'c1', color: UnoColor.red, type: UnoType.number, number: 7),
        const UnoCard(id: 'c2', color: UnoColor.yellow, type: UnoType.drawTwo),
        const UnoCard(id: 'c3', color: UnoColor.green, type: UnoType.number, number: 3),
        // Reversa de prueba para poder probar el gesto de cambio de sentido (RF-21).
        const UnoCard(id: 'c4', color: UnoColor.red, type: UnoType.reverse),
      ];

  void setupSoloGame({required int botCount, required String difficulty}) {
    _resetLocalActionState();
    _isMultiplayer = false;
    _botCount = botCount;
    _difficulty = difficulty;

    _players.clear();
    _players.add(PlayerModel(
      id: 'local_player',
      name: 'Tú',
      seatIndex: 0,
      cards: _manoInicialPrueba(),
    ));

    for (int i = 1; i <= _botCount; i++) {
      _players.add(PlayerModel(
        id: 'bot_$i',
        name: 'Bot $i ($_difficulty)',
        seatIndex: i,
        cards: <UnoCard>[
          const UnoCard(id: 'b1', color: UnoColor.blue, type: UnoType.number, number: 5),
        ],
      ));
    }

    _statusMessage = 'Modo Solo ($botCount Bots - $_difficulty)';
    notifyListeners();
  }

  void setupMultiplayerGame(List<PlayerModel> lanPlayers, {String? localPlayerId}) {
    _resetLocalActionState();
    _isMultiplayer = true;
    _players.clear();

    if (lanPlayers.isNotEmpty) {
      final List<PlayerModel> ordenados = List<PlayerModel>.from(lanPlayers)
        ..sort((PlayerModel a, PlayerModel b) => a.seatIndex.compareTo(b.seatIndex));
      int localIdx = localPlayerId == null
          ? 0
          : ordenados.indexWhere((PlayerModel p) => p.id == localPlayerId);
      if (localIdx < 0) localIdx = 0;

      for (int offset = 0; offset < ordenados.length; offset++) {
        final PlayerModel p = ordenados[(localIdx + offset) % ordenados.length];
        final bool esLocal = offset == 0;
        final List<UnoCard> cartas = p.cards.isNotEmpty
            ? List<UnoCard>.from(p.cards)
            : (esLocal ? _manoInicialPrueba() : _manoInicialPrueba());
        _players.add(PlayerModel(
          id: p.id,
          name: p.name,
          seatIndex: p.seatIndex,
          isReady: p.isReady,
          cards: cartas,
          rotation: p.rotation,
          isBot: p.isBot,
        ));
      }
    }

    _statusMessage = 'Modo Multijugador LAN (${_players.length} Jugadores)';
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

    _discardPile.add(const UnoCard(
      id: 'initial',
      color: UnoColor.red,
      type: UnoType.number,
      number: 7,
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
    _physicsLoopTimer?.cancel();
    physicsEngine.dispose();
    super.dispose();
  }
}
