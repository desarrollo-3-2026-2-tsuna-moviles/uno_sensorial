import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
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
  String get myPlayerId => netService.myPlayerId;
  int get mySeatIndex => netService.mySeatIndex;
  bool get gameStarted => netService.gameStarted;

  List<PlayerModel> get players {
    return netService.players
        .map((PlayerInfo p) => PlayerModel(
              id: p.id,
              name: p.name,
              seatIndex: p.seatIndex,
              isBot: p.isBot,
            ))
        .toList();
  }

  Map<String, vmath.Quaternion> get playerOrientations => netService.playerOrientations;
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
