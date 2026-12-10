import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../models/card_model.dart';
import '../models/player_model.dart';
import '../services/lan_network_service.dart';

/// ViewModel que conecta la interfaz del Lobby LAN con la lógica de red
class LobbyViewModel extends ChangeNotifier {
  final LanNetworkService netService;

  bool _isLoading = false;

  LobbyViewModel({required this.netService}) {
    netService.addListener(notifyListeners);
  }

  bool get isLoading => _isLoading;
  String get localIp => netService.localIp;
  bool get isHost => netService.isHost;
  bool get isConnected => netService.isConnected;
  bool get isReconnecting => netService.isReconnecting;
  bool get isOnlineMode => netService.isOnlineMode;
  String? get onlineRoomCode => netService.onlineRoomCode;
  List<DiscoveredRoom> get onlineRooms => netService.onlineRooms;
  bool get isFetchingOnlineRooms => netService.isFetchingOnlineRooms;
  String get myPlayerId => netService.myPlayerId;
  int get mySeatIndex => netService.mySeatIndex;
  bool get gameStarted => netService.gameStarted;

  List<PlayerModel> get players {
    return netService.players
        .map((PlayerInfo p) => PlayerModel(
              id: p.id,
              name: p.name,
              seatIndex: p.seatIndex,
              isReady: p.isReady,
              isBot: p.isBot,
            ))
        .toList();
  }

  bool isBotPlayer(String playerId) => netService.isBotPlayer(playerId);

  bool get allPlayersReady => netService.allPlayersReady;

  void setReady(bool ready) => netService.sendReady(ready);

  Map<String, vmath.Quaternion> get playerOrientations => netService.playerOrientations;
  Map<String, List<UnoCard>> get revealedHands => netService.revealedHands;

  void sendHandReveal(List<UnoCard> cards) => netService.sendHandReveal(cards);
  List<DiscoveredRoom> get discoveredRooms => netService.discoveredRooms;
  bool get isDiscovering => netService.isDiscovering;
  GameStateSnapshot? get latestGameState => netService.latestGameState;
  Stream<GameActionMessage> get gameActions => netService.gameActions;
  Stream<GameStateSnapshot> get gameStates => netService.gameStates;

  /// RF-31: alertas de jugadores desconectados (o del anfitrión perdido).
  Stream<DisconnectionEvent> get disconnections => netService.disconnections;

  Future<bool> startRoomDiscovery() => netService.startRoomDiscovery();

  void stopRoomDiscovery() => netService.stopRoomDiscovery();

  Future<bool> refreshDiscoveredRooms() async {
    netService.clearDiscoveredRooms();
    return netService.startRoomDiscovery();
  }

  void sendGameAction(
    String type, {
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) {
    netService.sendGameAction(type, payload: payload);
  }

  void broadcastGameState(
    GameStateSnapshot state, {
    Map<String, List<Map<String, dynamic>>>? handsByPlayerId,
  }) {
    netService.broadcastGameState(state, handsByPlayerId: handsByPlayerId);
  }

  Future<void> fetchLocalIp() async {
    await netService.fetchLocalIp();
  }

  Future<bool> startHost(String playerName) async {
    _isLoading = true;
    notifyListeners();
    final bool success = await netService.startHost(playerName: playerName);
    _isLoading = false;
    notifyListeners();
    return success;
  }

  Future<bool> connectToHost(String hostIp, String playerName) async {
    _isLoading = true;
    notifyListeners();
    final bool success = await netService.connectToHost(hostIp, playerName: playerName);
    _isLoading = false;
    notifyListeners();
    return success;
  }

  Future<String?> startOnlineHost(
    String playerName, {
    String? serverUrl,
  }) async {
    _isLoading = true;
    notifyListeners();
    final String? code = await netService.startOnlineHost(
      playerName: playerName,
      serverUrl: serverUrl ?? LanNetworkService.defaultOnlineServerUrl,
    );
    _isLoading = false;
    notifyListeners();
    return code;
  }

  Future<bool> connectToOnlineRoom(
    String roomCode,
    String playerName, {
    String? serverUrl,
  }) async {
    _isLoading = true;
    notifyListeners();
    final bool success = await netService.connectToOnlineRoom(
      roomCode,
      playerName: playerName,
      serverUrl: serverUrl ?? LanNetworkService.defaultOnlineServerUrl,
    );
    _isLoading = false;
    notifyListeners();
    return success;
  }

  Future<List<DiscoveredRoom>> fetchOnlineRooms({String? serverUrl}) {
    return netService.fetchOnlineRooms(
      serverUrl: serverUrl ?? LanNetworkService.defaultOnlineServerUrl,
    );
  }

  /// Solo el host: inicia la partida para todos
  void startGame() {
    netService.sendStartGame();
  }

  /// RF-29/RF-30: Empieza a enviar la orientación a 20 Hz
  void startMotionSync(vmath.Quaternion Function() leerRotacion) {
    netService.startMotionSync(leerRotacion);
  }

  void stopMotionSync() {
    netService.stopMotionSync();
  }

  Future<void> disconnect() async {
    await netService.stopService();
    notifyListeners();
  }

  @override
  void dispose() {
    netService.removeListener(notifyListeners);
    super.dispose();
  }
}

Map<String, T> _mapearPorRival<T>({
  required List<PlayerModel> mesa,
  required List<PlayerModel> jugadoresRed,
  required String miId,
  required Map<String, T> datosPorId,
}) {
  final Map<String, T> resultado = <String, T>{};
  if (mesa.length <= 1 || datosPorId.isEmpty) return resultado;

  final List<PlayerModel> rivalesMesa = mesa.sublist(1);
  final List<PlayerModel> remotos = jugadoresRed.where((PlayerModel p) => p.id != miId).toList()
    ..sort((PlayerModel a, PlayerModel b) => a.seatIndex.compareTo(b.seatIndex));

  for (int i = 0; i < rivalesMesa.length; i++) {
    final String idMesa = rivalesMesa[i].id;
    final T? directa = datosPorId[idMesa];
    if (directa != null) {
      resultado[idMesa] = directa;
    } else if (i < remotos.length) {
      final T? porAsiento = datosPorId[remotos[i].id];
      if (porAsiento != null) resultado[idMesa] = porAsiento;
    }
  }
  return resultado;
}

/// Asigna a cada rival de la mesa la orientación de su teléfono.
///
/// - Si el rival de la mesa tiene el mismo id que un jugador de la red, se usa directamente.
/// - Si no (por ejemplo, mientras la partida en red use jugadores de relleno),
///   se emparejan por orden de asiento: el 1.º rival de la mesa con el 1.º
///   jugador remoto, y así sucesivamente.
///
/// [mesa] tiene al jugador local en la posición 0, como en `VrTableScene`.
Map<String, vmath.Quaternion> orientacionesDeRivales({
  required List<PlayerModel> mesa,
  required List<PlayerModel> jugadoresRed,
  required String miId,
  required Map<String, vmath.Quaternion> orientaciones,
}) =>
    _mapearPorRival<vmath.Quaternion>(
      mesa: mesa,
      jugadoresRed: jugadoresRed,
      miId: miId,
      datosPorId: orientaciones,
    );

/// Asigna a cada rival de la mesa las cartas que está mostrando al voltear su teléfono.
Map<String, List<UnoCard>> manosReveladasDeRivales({
  required List<PlayerModel> mesa,
  required List<PlayerModel> jugadoresRed,
  required String miId,
  required Map<String, List<UnoCard>> manosReveladas,
}) =>
    _mapearPorRival<List<UnoCard>>(
      mesa: mesa,
      jugadoresRed: jugadoresRed,
      miId: miId,
      datosPorId: manosReveladas,
    );
