import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../models/card_model.dart';

/// Modelo de información de jugador transmitido por la red LAN
class PlayerInfo {
  final String id;
  String name; // RF-28: el host lo actualiza cuando el cliente envía su nombre
  final int seatIndex;
  bool isReady;
  vmath.Quaternion rotation;

  /// RF-31: true cuando el jugador se desconectó en plena partida y un bot juega por él.
  bool isBot;

  PlayerInfo({
    required this.id,
    required this.name,
    required this.seatIndex,
    this.isReady = false,
    vmath.Quaternion? rotation,
    this.isBot = false,
  }) : rotation = rotation ?? vmath.Quaternion.identity();

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'seatIndex': seatIndex,
        'isReady': isReady,
        'isBot': isBot,
      };

  factory PlayerInfo.fromJson(Map<String, dynamic> json) => PlayerInfo(
        id: json['id'] as String,
        name: json['name'] as String,
        seatIndex: json['seatIndex'] as int,
        isReady: json['isReady'] as bool? ?? false,
        isBot: json['isBot'] == true,
      );
}

/// RF-31: aviso de desconexión que la interfaz muestra como alerta.
class DisconnectionEvent {
  final String playerId;
  final String playerName;

  /// true si un bot tomó el lugar del jugador (la partida sigue).
  final bool replacedByBot;

  /// true si el que se perdió fue el anfitrión (solo lo recibe un cliente).
  final bool hostLost;

  const DisconnectionEvent({
    required this.playerId,
    required this.playerName,
    this.replacedByBot = false,
    this.hostLost = false,
  });

  String get message {
    if (hostLost) return 'Se perdió la conexión con el anfitrión';
    if (replacedByBot) return '$playerName se desconectó. Un bot juega por él';
    return '$playerName salió de la sala';
  }
}

/// Sala anunciada en la red local mediante difusión UDP (RF-26) o en el servidor online.
class DiscoveredRoom {
  final String roomName;
  final String hostName;
  final String hostIp;
  final int port;
  final int playerCount;
  final DateTime lastSeen;
  final String? roomCode;
  final bool isOnline;

  const DiscoveredRoom({
    required this.roomName,
    required this.hostName,
    required this.hostIp,
    required this.port,
    required this.playerCount,
    required this.lastSeen,
    this.roomCode,
    this.isOnline = false,
  });

  String get key => isOnline && roomCode != null ? 'online:$roomCode' : '$hostIp:$port';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': 'uno_room_beacon',
        'roomName': roomName,
        'hostName': hostName,
        'hostIp': hostIp,
        'port': port,
        'playerCount': playerCount,
      };

  static DiscoveredRoom? fromJson(
    Map<String, dynamic> json, {
    String? fallbackIp,
    DateTime? now,
  }) {
    if (json['type'] != 'uno_room_beacon') return null;
    final Object? rawName = json['roomName'];
    final Object? rawHost = json['hostName'];
    final Object? rawPort = json['port'];
    final Object? rawCount = json['playerCount'];
    final Object? rawIp = json['hostIp'];

    final InternetAddress? parsedRaw =
        rawIp is String ? InternetAddress.tryParse(rawIp.trim()) : null;
    final InternetAddress? parsedFallback =
        fallbackIp != null ? InternetAddress.tryParse(fallbackIp.trim()) : null;

    final bool rawValid =
        parsedRaw != null && parsedRaw.type == InternetAddressType.IPv4;
    final bool fallbackValid =
        parsedFallback != null && parsedFallback.type == InternetAddressType.IPv4;

    final String ip;
    if (rawValid && (!parsedRaw.isLoopback || !fallbackValid || parsedFallback.isLoopback)) {
      ip = parsedRaw.address;
    } else if (fallbackValid) {
      ip = parsedFallback.address;
    } else {
      return null;
    }

    return DiscoveredRoom(
      roomName: rawName is String && rawName.trim().isNotEmpty ? rawName.trim() : 'Sala UNO',
      hostName: rawHost is String && rawHost.trim().isNotEmpty ? rawHost.trim() : 'Anfitrión',
      hostIp: ip,
      port: rawPort is int ? rawPort : LanNetworkService.defaultPort,
      playerCount: rawCount is int ? rawCount : 1,
      lastSeen: now ?? DateTime.now(),
    );
  }
}

/// Acción de juego enviada por un cliente al host autoritativo (RF-29).
class GameActionMessage {
  final String playerId;
  final String type;
  final Map<String, dynamic> payload;

  const GameActionMessage({
    required this.playerId,
    required this.type,
    this.payload = const <String, dynamic>{},
  });
}

/// Estado autoritativo de la partida difundido por el host (RF-29).
class GameStateSnapshot {
  final List<Map<String, dynamic>> hand;
  final Map<String, int> cardCounts;
  final Map<String, dynamic>? topCard;
  final int currentTurnSeat;
  final int direction;
  final String? winnerId;
  final int sequence;
  final String? activeColor;
  final int? deckCount;
  final String? unoVulnerablePlayerId;
  final String? statusMessage;

  const GameStateSnapshot({
    required this.hand,
    required this.cardCounts,
    required this.topCard,
    required this.currentTurnSeat,
    required this.direction,
    this.winnerId,
    this.sequence = 0,
    this.activeColor,
    this.deckCount,
    this.unoVulnerablePlayerId,
    this.statusMessage,
  });

  GameStateSnapshot copyWithHand(List<Map<String, dynamic>> newHand) {
    return GameStateSnapshot(
      hand: newHand,
      cardCounts: cardCounts,
      topCard: topCard,
      currentTurnSeat: currentTurnSeat,
      direction: direction,
      winnerId: winnerId,
      sequence: sequence,
      activeColor: activeColor,
      deckCount: deckCount,
      unoVulnerablePlayerId: unoVulnerablePlayerId,
      statusMessage: statusMessage,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': 'estado_partida',
        'hand': hand,
        'cardCounts': cardCounts,
        'topCard': topCard,
        'currentTurnSeat': currentTurnSeat,
        'direction': direction,
        'winnerId': winnerId,
        'sequence': sequence,
        if (activeColor != null) 'activeColor': activeColor,
        if (deckCount != null) 'deckCount': deckCount,
        if (unoVulnerablePlayerId != null) 'unoVulnerablePlayerId': unoVulnerablePlayerId,
        if (statusMessage != null) 'statusMessage': statusMessage,
      };

  static GameStateSnapshot? fromJson(Map<String, dynamic> json) {
    if (json['type'] != 'estado_partida') return null;
    final Object? rawTurn = json['currentTurnSeat'];
    final Object? rawDir = json['direction'];
    if (rawTurn is! int || rawDir is! int) return null;

    final List<Map<String, dynamic>> parsedHand = <Map<String, dynamic>>[];
    if (json['hand'] is List<dynamic>) {
      for (final dynamic item in json['hand'] as List<dynamic>) {
        if (item is Map<String, dynamic>) {
          parsedHand.add(Map<String, dynamic>.from(item));
        }
      }
    }

    final Map<String, int> parsedCounts = <String, int>{};
    if (json['cardCounts'] is Map<String, dynamic>) {
      (json['cardCounts'] as Map<String, dynamic>).forEach((String k, dynamic v) {
        if (v is int) parsedCounts[k] = v;
      });
    }

    final Object? rawTop = json['topCard'];
    final Map<String, dynamic>? parsedTop =
        rawTop is Map<String, dynamic> ? Map<String, dynamic>.from(rawTop) : null;

    return GameStateSnapshot(
      hand: parsedHand,
      cardCounts: parsedCounts,
      topCard: parsedTop,
      currentTurnSeat: rawTurn,
      direction: rawDir,
      winnerId: json['winnerId'] is String ? json['winnerId'] as String : null,
      sequence: json['sequence'] is int ? json['sequence'] as int : 0,
      activeColor: json['activeColor'] is String ? json['activeColor'] as String : null,
      deckCount: json['deckCount'] is int ? json['deckCount'] as int : null,
      unoVulnerablePlayerId:
          json['unoVulnerablePlayerId'] is String ? json['unoVulnerablePlayerId'] as String : null,
      statusMessage: json['statusMessage'] is String ? json['statusMessage'] as String : null,
    );
  }
}

/// Servicio de Capa Data/Service que gestiona conexiones de Sockets TCP/WebSocket en red local
class LanNetworkService extends ChangeNotifier {
  static const int defaultPort = 4040;
  static const int defaultDiscoveryPort = 4041;
  static const String defaultOnlineServerUrl = 'https://uno.tsuna2001.win';
  static const Duration discoveryBroadcastInterval = Duration(seconds: 1);
  static const Duration discoveryRoomTtl = Duration(seconds: 5);

  /// RF-31: cada cuánto se envía un ping por el WebSocket. Si no llega respuesta,
  /// el socket se cierra solo y se detecta la desconexión (p. ej. el celular perdió el Wi-Fi).
  static const Duration heartbeatInterval = Duration(seconds: 10);

  /// Retrasos progresivos para reconexión automática ante microcortes de red.
  static const List<Duration> defaultReconnectDelays = <Duration>[
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 3),
    Duration(seconds: 4),
  ];

  /// RF-31: tiempo que espera un bot antes de jugar su turno (para que se vea la jugada).
  static const Duration botTurnDelay = Duration(milliseconds: 1200);

  /// Tipos de acción válidos de un cliente hacia el host (RF-29 / §3.1.4).
  static const Set<String> clientGameActions = <String>{
    'jugar_carta',
    'robar_carta',
    'cantar_uno',
    'atrapar_uno',
    'salir',
  };

  /// RF-29/RF-30: Frecuencia de sincronización de vectores = 20 Hz (1000 ms / 20 = 50 ms)
  static const int syncIntervalMs = 50;
  Timer? _syncTimer;

  /// Se vuelve true cuando el host inicia la partida (se avisa a todos los clientes)
  bool _gameStarted = false;

  HttpServer? _server;
  WebSocket? _clientSocket;
  WebSocket? _onlineHostSocket;
  bool _isOnlineMode = false;
  String? _onlineRoomCode;
  List<DiscoveredRoom> _onlineRooms = <DiscoveredRoom>[];
  bool _isFetchingOnlineRooms = false;

  RawDatagramSocket? _beaconSocket;
  Timer? _beaconTimer;
  String _roomName = 'Sala UNO';
  int _hostPort = defaultPort;
  int _discoveryPort = defaultDiscoveryPort;
  String _broadcastAddress = '255.255.255.255';
  List<InternetAddress> _broadcastTargets = <InternetAddress>[];

  RawDatagramSocket? _discoverySocket;
  Timer? _discoveryPruneTimer;
  int _discoveryScanToken = 0;
  bool _isDiscovering = false;
  final Map<String, DiscoveredRoom> _discoveredRooms = <String, DiscoveredRoom>{};

  static const MethodChannel _wifiMulticastChannel = MethodChannel('uno_game/wifi_multicast');

  final StreamController<GameActionMessage> _gameActionController =
      StreamController<GameActionMessage>.broadcast();
  final StreamController<GameStateSnapshot> _gameStateController =
      StreamController<GameStateSnapshot>.broadcast();
  GameStateSnapshot? _latestGameState;

  /// RF-31: alertas de desconexión para la interfaz.
  final StreamController<DisconnectionEvent> _disconnectionController =
      StreamController<DisconnectionEvent>.broadcast();

  /// RF-31: turno pendiente de un bot (solo host).
  Timer? _botTurnTimer;

  /// Sockets de los clientes conectados (solo host), indexados por id de jugador.
  final Map<String, WebSocket> _hostSockets = <String, WebSocket>{};

  /// Contador incremental para ids de cliente: nunca se reutiliza un id dentro de una sala.
  int _nextClientNumber = 1;

  bool _disposed = false;

  final List<Duration> _reconnectDelays;
  bool _isReconnecting = false;
  int _reconnectGeneration = 0;
  bool _roomClosedByHost = false;
  String? _lastHostIp;
  int _lastHostPort = defaultPort;
  String _lastPlayerName = 'Jugador';
  String _lastOnlineServerUrl = defaultOnlineServerUrl;
  vmath.Quaternion? _lastSentMotion;
  DateTime? _lastMotionSentAt;

  String _localIp = 'Obteniendo IP...';
  bool _isHost = false;
  bool _isConnected = false;
  String _myPlayerId = '';
  int _mySeatIndex = 0;

  final List<PlayerInfo> _players = <PlayerInfo>[];
  final Map<String, vmath.Quaternion> _playerOrientations = <String, vmath.Quaternion>{};
  final Map<String, List<UnoCard>> _revealedHands = <String, List<UnoCard>>{};

  String get localIp => _localIp;
  bool get isHost => _isHost;
  bool get isConnected => _isConnected;
  bool get isReconnecting => _isReconnecting;
  bool get isOnlineMode => _isOnlineMode;
  String? get onlineRoomCode => _onlineRoomCode;
  List<DiscoveredRoom> get onlineRooms => List<DiscoveredRoom>.unmodifiable(_onlineRooms);
  bool get isFetchingOnlineRooms => _isFetchingOnlineRooms;
  String get myPlayerId => _myPlayerId;
  int get mySeatIndex => _mySeatIndex;
  bool get gameStarted => _gameStarted;
  List<PlayerInfo> get players => List<PlayerInfo>.unmodifiable(_players);
  bool get allPlayersReady => _players.length >= 2 && _players.every((PlayerInfo p) => p.isReady);
  Map<String, vmath.Quaternion> get playerOrientations => Map<String, vmath.Quaternion>.unmodifiable(_playerOrientations);
  Map<String, List<UnoCard>> get revealedHands => Map<String, List<UnoCard>>.unmodifiable(_revealedHands);
  List<DiscoveredRoom> get discoveredRooms {
    _pruneExpiredRooms();
    return List<DiscoveredRoom>.unmodifiable(_discoveredRooms.values);
  }
  bool get isDiscovering => _isDiscovering;
  Stream<GameActionMessage> get gameActions => _gameActionController.stream;
  Stream<GameStateSnapshot> get gameStates => _gameStateController.stream;
  GameStateSnapshot? get latestGameState => _latestGameState;
  Stream<DisconnectionEvent> get disconnections => _disconnectionController.stream;

  /// RF-31: true si el jugador con [playerId] está siendo controlado por un bot.
  bool isBotPlayer(String playerId) {
    for (final PlayerInfo p in _players) {
      if (p.id == playerId) return p.isBot;
    }
    return false;
  }

  LanNetworkService({List<Duration>? reconnectDelays})
      : _reconnectDelays = reconnectDelays ?? defaultReconnectDelays {
    fetchLocalIp();
  }

  Future<String> fetchLocalIp() async {
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );

      for (final NetworkInterface interface in interfaces) {
        for (final InternetAddress address in interface.addresses) {
          if (!address.isLoopback && _isPrivateLanAddress(address.address)) {
            _localIp = address.address;
            notifyListeners();
            return _localIp;
          }
        }
      }

      if (interfaces.isNotEmpty && interfaces.first.addresses.isNotEmpty) {
        _localIp = interfaces.first.addresses.first.address;
        notifyListeners();
        return _localIp;
      }
    } catch (e) {
      debugPrint('Error obteniendo IP local: $e');
    }

    _localIp = '127.0.0.1';
    notifyListeners();
    return _localIp;
  }

  /// Rangos privados RFC 1918: 10.0.0.0/8, 172.16.0.0/12 y 192.168.0.0/16.
  static bool _isPrivateLanAddress(String ip) {
    final List<String> parts = ip.split('.');
    if (parts.length != 4) return false;
    final int? a = int.tryParse(parts[0]);
    final int? b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
  }

  /// RF-25: Crear sala. Este celular se vuelve el servidor (host).
  Future<bool> startHost({
    String playerName = 'Anfitrión',
    int port = defaultPort,
    String? roomName,
    int discoveryPort = defaultDiscoveryPort,
    bool enableDiscovery = true,
    String broadcastAddress = '255.255.255.255',
  }) async {
    try {
      await stopService();

      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _isHost = true;
      _isConnected = true;
      _myPlayerId = 'host_0';
      _mySeatIndex = 0;
      _hostPort = port;
      _discoveryPort = discoveryPort;
      _broadcastAddress = broadcastAddress;
      _roomName = (roomName != null && roomName.trim().isNotEmpty)
          ? roomName.trim()
          : 'Sala de $playerName';

      final PlayerInfo hostPlayer = PlayerInfo(
        id: _myPlayerId,
        name: playerName,
        seatIndex: 0,
        isReady: true,
      );
      _players.clear();
      _players.add(hostPlayer);
      _nextClientNumber = 1;
      _playerOrientations[_myPlayerId] = vmath.Quaternion.identity();

      _server!.listen((HttpRequest request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          final String? resumeId = request.uri.queryParameters['resumePlayerId'];
          final WebSocket socket = await WebSocketTransformer.upgrade(request);
          _handleNewClientConnection(socket, resumePlayerId: resumeId);
        } else if (request.uri.path == '/room-info' && !_gameStarted) {
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.add(_buildBeaconBytes());
          await request.response.close();
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      });

      if (enableDiscovery) {
        await fetchLocalIp();
        if (broadcastAddress == '255.255.255.255') {
          _broadcastTargets = await _computeBroadcastTargets();
        } else {
          final InternetAddress? customTarget = InternetAddress.tryParse(broadcastAddress);
          _broadcastTargets = customTarget != null
              ? <InternetAddress>[customTarget]
              : <InternetAddress>[InternetAddress('255.255.255.255')];
        }
        await _startDiscoveryBeacon();
      }

      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error iniciando servidor Host: $e');
      _isHost = false;
      _isConnected = false;
      notifyListeners();
      return false;
    }
  }

  static Future<List<InternetAddress>> _computeBroadcastTargets() async {
    final Map<String, InternetAddress> targets = <String, InternetAddress>{
      '255.255.255.255': InternetAddress('255.255.255.255'),
    };
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final NetworkInterface iface in interfaces) {
        for (final InternetAddress addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final List<String> parts = addr.address.split('.');
          if (parts.length == 4) {
            final String subnetBroadcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
            final InternetAddress? parsed = InternetAddress.tryParse(subnetBroadcast);
            if (parsed != null) targets[parsed.address] = parsed;
          }
        }
      }
    } catch (_) {}
    return targets.values.toList();
  }

  Future<void> _setAndroidMulticastLock(bool acquire) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _wifiMulticastChannel.invokeMethod<void>(acquire ? 'acquire' : 'release');
    } catch (_) {}
  }

  List<int> _buildBeaconBytes() {
    final String hostName = _players.isNotEmpty ? _players.first.name : 'Anfitrión';
    final Map<String, dynamic> beacon = <String, dynamic>{
      'type': 'uno_room_beacon',
      'roomName': _roomName,
      'hostName': hostName,
      'hostIp': _localIp,
      'port': _hostPort,
      'playerCount': _players.length,
    };
    return utf8.encode(jsonEncode(beacon));
  }

  Future<void> _startDiscoveryBeacon() async {
    try {
      RawDatagramSocket socket;
      try {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          _discoveryPort,
          reuseAddress: false,
        );
      } catch (_) {
        socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      }
      _beaconSocket = socket;
      socket.broadcastEnabled = true;
      socket.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? datagram = socket.receive();
        if (datagram == null) return;
        try {
          final Object? decoded = jsonDecode(utf8.decode(datagram.data));
          if (!_gameStarted &&
              decoded is Map<String, dynamic> &&
              decoded['type'] == 'uno_room_probe') {
            socket.send(_buildBeaconBytes(), datagram.address, datagram.port);
          }
        } catch (_) {}
      });
      _sendDiscoveryBeacon();
      _beaconTimer = Timer.periodic(discoveryBroadcastInterval, (_) => _sendDiscoveryBeacon());
    } catch (e) {
      debugPrint('No se pudo iniciar anuncio UDP: $e');
    }
  }

  void _sendDiscoveryBeacon() {
    final RawDatagramSocket? socket = _beaconSocket;
    if (socket == null || !_isHost || _gameStarted) return;
    final List<int> bytes = _buildBeaconBytes();
    final List<InternetAddress> targets = _broadcastTargets.isNotEmpty
        ? _broadcastTargets
        : <InternetAddress>[InternetAddress(_broadcastAddress)];
    for (final InternetAddress target in targets) {
      try {
        socket.send(bytes, target, _discoveryPort);
      } catch (e) {
        debugPrint('Error enviando anuncio UDP a ${target.address}: $e');
      }
    }
  }

  void _stopDiscoveryBeacon() {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _beaconSocket?.close();
    _beaconSocket = null;
  }

  /// RF-26: Escucha anuncios UDP en la red local para listar salas disponibles,
  /// y opcionalmente escanea la subred /24 por HTTP (`/room-info`) como respaldo.
  Future<bool> startRoomDiscovery({
    int discoveryPort = defaultDiscoveryPort,
    int hostPort = defaultPort,
    bool enableSubnetScan = true,
  }) async {
    stopRoomDiscovery();
    final int scanToken = ++_discoveryScanToken;
    try {
      await _setAndroidMulticastLock(true);
      RawDatagramSocket socket;
      try {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
      } catch (_) {
        // Si otro socket local (p. ej. host en el mismo dispositivo) ya usa discoveryPort,
        // usamos un puerto efímero y recibimos la respuesta unicast de la sonda activa.
        socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      }
      _discoverySocket = socket;
      socket.broadcastEnabled = true;
      _isDiscovering = true;
      socket.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? datagram = socket.receive();
        if (datagram == null) return;
        try {
          final Object? decoded = jsonDecode(utf8.decode(datagram.data));
          if (decoded is! Map<String, dynamic>) return;
          final DiscoveredRoom? room = DiscoveredRoom.fromJson(
            decoded,
            fallbackIp: datagram.address.address,
          );
          if (room == null) return;
          _discoveredRooms[room.key] = room;
          _pruneExpiredRooms();
          notifyListeners();
        } catch (_) {}
      });

      // Sonda activa: pide respuesta inmediata a los hosts ya abiertos en la red.
      final List<int> probeBytes = utf8.encode(jsonEncode(const <String, dynamic>{
        'type': 'uno_room_probe',
      }));
      final List<InternetAddress> targets = await _computeBroadcastTargets();
      targets.add(InternetAddress.loopbackIPv4);
      for (final InternetAddress target in targets) {
        try {
          socket.send(probeBytes, target, discoveryPort);
        } catch (_) {}
      }

      _discoveryPruneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final int before = _discoveredRooms.length;
        _pruneExpiredRooms();
        if (_discoveredRooms.length != before) notifyListeners();
      });

      if (enableSubnetScan) {
        unawaited(_scanLanSubnet(hostPort: hostPort, token: scanToken));
      }

      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error iniciando búsqueda UDP: $e');
      await _setAndroidMulticastLock(false);
      _isDiscovering = false;
      notifyListeners();
      return false;
    }
  }

  /// Consulta directamente `/room-info` en [ip] (respaldo cuando el router bloquea UDP broadcast).
  Future<DiscoveredRoom?> probeRoomAtIp(
    String ip, {
    int port = defaultPort,
    Duration timeout = const Duration(milliseconds: 450),
  }) async {
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    try {
      final HttpClientRequest req = await client.get(ip, port, '/room-info').timeout(timeout);
      final HttpClientResponse res = await req.close().timeout(timeout);
      if (res.statusCode != HttpStatus.ok) return null;
      final String body = await utf8.decodeStream(res).timeout(timeout);
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      return DiscoveredRoom.fromJson(decoded, fallbackIp: ip);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _scanLanSubnet({required int hostPort, required int token}) async {
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      final Set<String> ownIps = <String>{};
      final Set<String> prefixes = <String>{};
      for (final NetworkInterface iface in interfaces) {
        for (final InternetAddress addr in iface.addresses) {
          if (addr.isLoopback || !_isPrivateLanAddress(addr.address)) continue;
          ownIps.add(addr.address);
          final List<String> parts = addr.address.split('.');
          if (parts.length == 4) {
            prefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
      }
      if (prefixes.isEmpty) return;

      final List<String> candidates = <String>[];
      for (final String prefix in prefixes) {
        for (int host = 1; host <= 254; host++) {
          final String ip = '$prefix.$host';
          if (!ownIps.contains(ip)) candidates.add(ip);
        }
      }

      const int batchSize = 32;
      for (int i = 0; i < candidates.length; i += batchSize) {
        if (_disposed || !_isDiscovering || token != _discoveryScanToken) return;
        final int end = (i + batchSize < candidates.length) ? i + batchSize : candidates.length;
        final List<Future<DiscoveredRoom?>> batch = <Future<DiscoveredRoom?>>[
          for (int j = i; j < end; j++) probeRoomAtIp(candidates[j], port: hostPort),
        ];
        final List<DiscoveredRoom?> results = await Future.wait(batch);
        if (_disposed || !_isDiscovering || token != _discoveryScanToken) return;
        bool added = false;
        for (final DiscoveredRoom? room in results) {
          if (room != null) {
            _discoveredRooms[room.key] = room;
            added = true;
          }
        }
        if (added) notifyListeners();
      }
    } catch (_) {}
  }

  void stopRoomDiscovery() {
    _discoveryScanToken++;
    _discoveryPruneTimer?.cancel();
    _discoveryPruneTimer = null;
    _discoverySocket?.close();
    _discoverySocket = null;
    _setAndroidMulticastLock(false);
    if (_isDiscovering) {
      _isDiscovering = false;
      notifyListeners();
    }
  }

  void clearDiscoveredRooms() {
    _discoveredRooms.clear();
    notifyListeners();
  }

  void _pruneExpiredRooms() {
    final DateTime now = DateTime.now();
    _discoveredRooms.removeWhere(
      (_, DiscoveredRoom room) => now.difference(room.lastSeen) > discoveryRoomTtl,
    );
  }

  void _handleNewClientConnection(WebSocket socket, {String? resumePlayerId}) {
    if (resumePlayerId != null && resumePlayerId.isNotEmpty && resumePlayerId != 'host_0') {
      PlayerInfo? existing;
      for (final PlayerInfo p in _players) {
        if (p.id == resumePlayerId) {
          existing = p;
          break;
        }
      }
      if (existing != null) {
        final WebSocket? oldSocket = _hostSockets.remove(resumePlayerId);
        if (oldSocket != null && oldSocket != socket) {
          unawaited(oldSocket.close().catchError((_) {}));
        }
        _hostSockets[resumePlayerId] = socket;
        socket.pingInterval = heartbeatInterval;
        existing.isBot = false;
        if (_latestGameState?.currentTurnSeat == existing.seatIndex) {
          _botTurnTimer?.cancel();
          _botTurnTimer = null;
        }

        final Map<String, dynamic> initPayload = <String, dynamic>{
          'type': 'init',
          'playerId': resumePlayerId,
          'seatIndex': existing.seatIndex,
          'players': _players.map((PlayerInfo p) => p.toJson()).toList(),
        };
        try {
          socket.add(jsonEncode(initPayload));
          if (_gameStarted) {
            socket.add(jsonEncode(<String, dynamic>{'type': 'start_game'}));
            final GameStateSnapshot? state = _latestGameState;
            if (state != null) {
              final List<Map<String, dynamic>>? clientHand = _lastHandsByPlayerId?[resumePlayerId];
              final GameStateSnapshot clientState =
                  clientHand != null ? state.copyWithHand(clientHand) : state;
              socket.add(jsonEncode(clientState.toJson()));
            }
          }
        } catch (_) {}

        _broadcastRoomState();
        socket.listen(
          (dynamic data) {
            _processReceivedMessage(data as String, fromClientId: resumePlayerId);
          },
          onDone: () {
            if (_hostSockets[resumePlayerId] != socket) return;
            _hostSockets.remove(resumePlayerId);
            _handleClientLeft(resumePlayerId);
          },
          onError: (_) {},
        );
        notifyListeners();
        return;
      }
    }

    // El asiento es el primer índice libre; el id es único aunque otros jugadores hayan salido.
    final Set<int> takenSeats = _players.map((PlayerInfo p) => p.seatIndex).toSet();
    int newSeatIndex = 1;
    while (takenSeats.contains(newSeatIndex)) {
      newSeatIndex++;
    }
    final String clientId = 'player_${_nextClientNumber++}';
    _hostSockets[clientId] = socket;
    socket.pingInterval = heartbeatInterval; // RF-31: detectar celulares que se caen sin cerrar
    final PlayerInfo newPlayer = PlayerInfo(
      id: clientId,
      name: 'Jugador ${newSeatIndex + 1}',
      seatIndex: newSeatIndex,
    );

    _players.add(newPlayer);
    _playerOrientations[clientId] = vmath.Quaternion.identity();

    final Map<String, dynamic> initPayload = <String, dynamic>{
      'type': 'init',
      'playerId': clientId,
      'seatIndex': newSeatIndex,
      'players': _players.map((PlayerInfo p) => p.toJson()).toList(),
    };
    socket.add(jsonEncode(initPayload));

    _broadcastRoomState();

    socket.listen(
      (dynamic data) {
        _processReceivedMessage(data as String, fromClientId: clientId);
      },
      onDone: () {
        // Solo limpiar si este socket sigue registrado (stopService ya pudo haberlo cerrado).
        if (_hostSockets[clientId] != socket) return;
        _hostSockets.remove(clientId);
        _handleClientLeft(clientId);
      },
      onError: (_) {
        // onDone se dispara después y hace la limpieza.
      },
    );

    notifyListeners();
  }

  /// RF-31: un cliente se fue. En la sala de espera simplemente sale de la lista;
  /// con la partida empezada conserva su asiento y lo reemplaza un bot.
  void _handleClientLeft(String clientId) {
    PlayerInfo? player;
    for (final PlayerInfo p in _players) {
      if (p.id == clientId) player = p;
    }
    if (player == null) return;

    if (!_gameStarted) {
      _players.remove(player);
      _playerOrientations.remove(clientId);
      _revealedHands.remove(clientId);
      _broadcastRoomState();
      _broadcastToClients(jsonEncode(<String, dynamic>{
        'type': 'jugador_desconectado',
        'playerId': clientId,
        'name': player.name,
        'replacedByBot': false,
      }));
      _emitDisconnection(DisconnectionEvent(playerId: clientId, playerName: player.name));
      notifyListeners();
      return;
    }

    player.isBot = true;
    _playerOrientations[clientId] = vmath.Quaternion.identity();
    if (_revealedHands.remove(clientId) != null) {
      _broadcastToClients(jsonEncode(<String, dynamic>{
        'type': 'hand_reveal',
        'playerId': clientId,
        'cards': <dynamic>[],
      }));
    }
    _broadcastRoomState();
    _broadcastToClients(jsonEncode(<String, dynamic>{
      'type': 'jugador_desconectado',
      'playerId': clientId,
      'name': player.name,
      'replacedByBot': true,
    }));
    _emitDisconnection(DisconnectionEvent(
      playerId: clientId,
      playerName: player.name,
      replacedByBot: true,
    ));

    // Si justo era el turno del jugador que se fue, el bot juega con el último estado.
    final GameStateSnapshot? state = _latestGameState;
    if (state != null && _lastHandsByPlayerId != null) {
      _scheduleBotTurn(state, _lastHandsByPlayerId!);
    }
    notifyListeners();
  }

  void _emitDisconnection(DisconnectionEvent event) {
    if (!_disposed) _disconnectionController.add(event);
  }

  /// RF-27: Unirse a una sala escribiendo la IP del host.
  Future<bool> connectToHost(String hostIp, {String playerName = 'Jugador', int port = defaultPort}) async {
    try {
      await stopService();

      _isHost = false;
      _lastHostIp = hostIp;
      _lastHostPort = port;
      _lastPlayerName = playerName;
      _roomClosedByHost = false;

      final String wsUrl = 'ws://$hostIp:$port';
      final WebSocket socket = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 8));
      socket.pingInterval = heartbeatInterval; // RF-31
      _clientSocket = socket;

      _isConnected = true;

      // RF-28: Le enviamos al host nuestro nombre para que aparezca en el lobby
      final Map<String, dynamic> joinPayload = <String, dynamic>{
        'type': 'join',
        'name': playerName,
      };
      _clientSocket!.add(jsonEncode(joinPayload));

      _attachLanClientSocket(socket);

      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error conectando a $hostIp:$port -> $e');
      _isConnected = false;
      notifyListeners();
      return false;
    }
  }

  void _attachLanClientSocket(WebSocket socket) {
    socket.listen(
      (dynamic data) {
        _processReceivedMessage(data as String);
      },
      onDone: () {
        // Si stopService o un reconnect ya soltó este socket, no se hace nada.
        if (_clientSocket != socket) return;
        _clientSocket = null;
        if (!_roomClosedByHost && !_disposed && _lastHostIp != null && _reconnectDelays.isNotEmpty) {
          unawaited(_attemptLanReconnect(_reconnectGeneration));
          return;
        }
        _isConnected = false;
        _gameStarted = false;
        stopMotionSync();
        // RF-31: se cayó el anfitrión (o el Wi-Fi de este celular).
        _emitDisconnection(DisconnectionEvent(
          playerId: _players.isNotEmpty ? _players.first.id : 'host_0',
          playerName: _players.isNotEmpty ? _players.first.name : 'Anfitrión',
          hostLost: true,
        ));
        notifyListeners();
      },
      onError: (dynamic error) {
        // onDone se dispara después y avisa la desconexión.
      },
    );
  }

  Future<void> _attemptLanReconnect(int gen) async {
    _isReconnecting = true;
    notifyListeners();

    for (final Duration delay in _reconnectDelays) {
      await Future<void>.delayed(delay);
      if (_disposed || gen != _reconnectGeneration) return;
      final String? hostIp = _lastHostIp;
      if (hostIp == null) break;

      try {
        final String query = _myPlayerId.isNotEmpty
            ? '?resumePlayerId=${Uri.encodeQueryComponent(_myPlayerId)}'
            : '';
        final String wsUrl = 'ws://$hostIp:$_lastHostPort$query';
        final WebSocket socket = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 5));
        if (_disposed || gen != _reconnectGeneration) {
          unawaited(socket.close().catchError((_) {}));
          return;
        }
        socket.pingInterval = heartbeatInterval;
        _clientSocket = socket;
        _isConnected = true;
        _isReconnecting = false;
        _roomClosedByHost = false;

        if (_myPlayerId.isEmpty) {
          socket.add(jsonEncode(<String, dynamic>{
            'type': 'join',
            'name': _lastPlayerName,
          }));
        }

        _attachLanClientSocket(socket);
        notifyListeners();
        return;
      } catch (e) {
        debugPrint('Reintento LAN fallido ($hostIp:$_lastHostPort): $e');
      }
    }

    if (_disposed || gen != _reconnectGeneration) return;
    _isReconnecting = false;
    _isConnected = false;
    _gameStarted = false;
    stopMotionSync();
    _emitDisconnection(DisconnectionEvent(
      playerId: _players.isNotEmpty ? _players.first.id : 'host_0',
      playerName: _players.isNotEmpty ? _players.first.name : 'Anfitrión',
      hostLost: true,
    ));
    notifyListeners();
  }

  static Uri _buildWsUri(String serverUrl, String path, Map<String, String> query) {
    final Uri base = Uri.parse(serverUrl.trim());
    final String wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    final String basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(
      scheme: wsScheme,
      path: '$basePath$path',
      queryParameters: query,
    );
  }

  /// Crea una sala en el servidor relay online y devuelve el código de sala asignado (o null si falla).
  Future<String?> startOnlineHost({
    String playerName = 'Anfitrión',
    String? roomName,
    String? roomCode,
    String serverUrl = defaultOnlineServerUrl,
  }) async {
    try {
      await stopService();

      final Map<String, String> query = <String, String>{
        'action': 'create',
        'name': playerName,
      };
      if (roomName != null && roomName.trim().isNotEmpty) {
        query['roomName'] = roomName.trim();
      }
      if (roomCode != null && roomCode.trim().isNotEmpty) {
        query['roomCode'] = roomCode.trim().toUpperCase();
      }

      _lastOnlineServerUrl = serverUrl;
      _lastPlayerName = playerName;

      final Uri wsUri = _buildWsUri(serverUrl, '/ws', query);
      final WebSocket socket =
          await WebSocket.connect(wsUri.toString()).timeout(const Duration(seconds: 8));
      socket.pingInterval = heartbeatInterval;
      _onlineHostSocket = socket;

      final Completer<String?> createdCompleter = Completer<String?>();
      _attachOnlineHostSocket(socket, createdCompleter: createdCompleter);

      final String? assignedCode = await createdCompleter.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => null,
      );
      if (assignedCode == null) {
        await stopService();
        return null;
      }
      return assignedCode;
    } catch (e) {
      debugPrint('Error creando sala online: $e');
      await stopService();
      return null;
    }
  }

  void _attachOnlineHostSocket(
    WebSocket socket, {
    Completer<String?>? createdCompleter,
    Completer<bool>? resumedCompleter,
  }) {
    socket.listen(
      (dynamic data) {
        try {
          final Object? decoded = jsonDecode(data as String);
          if (decoded is! Map<String, dynamic>) return;
          final Object? type = decoded['type'];
          if (type is! String) return;

          if (type == 'room_created' && createdCompleter != null && !createdCompleter.isCompleted) {
            final Object? code = decoded['roomCode'];
            if (code is! String || code.isEmpty) {
              createdCompleter.complete(null);
              return;
            }
            _isHost = true;
            _isOnlineMode = true;
            _isConnected = true;
            _myPlayerId = decoded['playerId'] is String
                ? decoded['playerId'] as String
                : 'host_0';
            _mySeatIndex = decoded['seatIndex'] is int ? decoded['seatIndex'] as int : 0;
            _onlineRoomCode = code;
            _playerOrientations[_myPlayerId] = vmath.Quaternion.identity();
            if (decoded['players'] is List<dynamic>) {
              _updatePlayersFromList(decoded['players'] as List<dynamic>);
            }
            notifyListeners();
            createdCompleter.complete(code);
            return;
          }

          if (type == 'room_resumed' && resumedCompleter != null && !resumedCompleter.isCompleted) {
            if (decoded['players'] is List<dynamic>) {
              _updatePlayersFromList(decoded['players'] as List<dynamic>);
            }
            resumedCompleter.complete(true);
            return;
          }

          if (type == 'error') {
            if (createdCompleter != null && !createdCompleter.isCompleted) {
              createdCompleter.complete(null);
              return;
            }
            if (resumedCompleter != null && !resumedCompleter.isCompleted) {
              resumedCompleter.complete(false);
              return;
            }
          }

          _handleOnlineHostMessage(type, decoded);
        } catch (e) {
          debugPrint('Error procesando mensaje del servidor online (host): $e');
        }
      },
      onDone: () {
        if (createdCompleter != null && !createdCompleter.isCompleted) {
          createdCompleter.complete(null);
        }
        if (resumedCompleter != null && !resumedCompleter.isCompleted) {
          resumedCompleter.complete(false);
        }
        if (_onlineHostSocket != socket) return;
        _onlineHostSocket = null;
        final String? code = _onlineRoomCode;
        if (!_disposed && code != null && _reconnectDelays.isNotEmpty) {
          unawaited(_attemptOnlineHostReconnect(_reconnectGeneration, code));
          return;
        }
        _isHost = false;
        _isOnlineMode = false;
        _isConnected = false;
        _gameStarted = false;
        _onlineRoomCode = null;
        stopMotionSync();
        _emitDisconnection(const DisconnectionEvent(
          playerId: 'server',
          playerName: 'Servidor',
          hostLost: true,
        ));
        notifyListeners();
      },
      onError: (_) {
        if (createdCompleter != null && !createdCompleter.isCompleted) {
          createdCompleter.complete(null);
        }
        if (resumedCompleter != null && !resumedCompleter.isCompleted) {
          resumedCompleter.complete(false);
        }
      },
    );
  }

  Future<void> _attemptOnlineHostReconnect(int gen, String roomCode) async {
    _isReconnecting = true;
    notifyListeners();

    for (final Duration delay in _reconnectDelays) {
      await Future<void>.delayed(delay);
      if (_disposed || gen != _reconnectGeneration) return;

      WebSocket? socket;
      try {
        final Uri wsUri = _buildWsUri(_lastOnlineServerUrl, '/ws', <String, String>{
          'action': 'resume_host',
          'room': roomCode,
        });
        socket = await WebSocket.connect(wsUri.toString()).timeout(const Duration(seconds: 5));
        if (_disposed || gen != _reconnectGeneration) {
          unawaited(socket.close().catchError((_) {}));
          return;
        }
        socket.pingInterval = heartbeatInterval;
        _onlineHostSocket = socket;

        final Completer<bool> resumedCompleter = Completer<bool>();
        _attachOnlineHostSocket(socket, resumedCompleter: resumedCompleter);
        final bool ok = await resumedCompleter.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () => false,
        );
        if (_disposed || gen != _reconnectGeneration) {
          if (_onlineHostSocket == socket) _onlineHostSocket = null;
          unawaited(socket.close().catchError((_) {}));
          return;
        }
        if (ok) {
          _isReconnecting = false;
          _isConnected = true;
          _isHost = true;
          _isOnlineMode = true;
          notifyListeners();
          return;
        }
        // El servidor rechazó la reanudación (p. ej. la sala expiró).
        if (_onlineHostSocket == socket) _onlineHostSocket = null;
        unawaited(socket.close().catchError((_) {}));
        break;
      } catch (e) {
        debugPrint('Reintento host online fallido ($roomCode): $e');
        if (socket != null && _onlineHostSocket == socket) {
          _onlineHostSocket = null;
        }
      }
    }

    if (_disposed || gen != _reconnectGeneration) return;
    _isReconnecting = false;
    _isHost = false;
    _isOnlineMode = false;
    _isConnected = false;
    _gameStarted = false;
    _onlineRoomCode = null;
    stopMotionSync();
    _emitDisconnection(const DisconnectionEvent(
      playerId: 'server',
      playerName: 'Servidor',
      hostLost: true,
    ));
    notifyListeners();
  }

  void _handleOnlineHostMessage(String type, Map<String, dynamic> msg) {
    if (type == 'room_state') {
      if (msg['players'] is List<dynamic>) {
        _updatePlayersFromList(msg['players'] as List<dynamic>);
      }
      return;
    }

    if (type == 'client_resumed') {
      final Object? id = msg['playerId'];
      if (id is! String) return;
      for (final PlayerInfo p in _players) {
        if (p.id == id) {
          p.isBot = false;
          if (_latestGameState?.currentTurnSeat == p.seatIndex) {
            _botTurnTimer?.cancel();
            _botTurnTimer = null;
          }
          break;
        }
      }
      _broadcastRoomState();
      final GameStateSnapshot? state = _latestGameState;
      if (state != null) {
        final List<Map<String, dynamic>>? clientHand = _lastHandsByPlayerId?[id];
        final GameStateSnapshot clientState =
            clientHand != null ? state.copyWithHand(clientHand) : state;
        final Map<String, dynamic> payload = clientState.toJson()..['targetPlayerId'] = id;
        try {
          _onlineHostSocket?.add(jsonEncode(payload));
        } catch (_) {}
      }
      notifyListeners();
      return;
    }

    if (type == 'client_left') {
      final Object? id = msg['playerId'];
      if (id is String) {
        _handleClientLeft(id);
      }
      return;
    }

    if (type == 'jugador_desconectado') {
      final Object? id = msg['playerId'];
      final Object? name = msg['name'];
      if (id is! String || name is! String) return;
      final bool replacedByBot = msg['replacedByBot'] == true;
      if (replacedByBot) {
        _playerOrientations[id] = vmath.Quaternion.identity();
      } else {
        _playerOrientations.remove(id);
      }
      _revealedHands.remove(id);
      _emitDisconnection(DisconnectionEvent(
        playerId: id,
        playerName: name,
        replacedByBot: replacedByBot,
      ));
      notifyListeners();
      return;
    }

    if (type == 'motion') {
      final Object? senderId = msg['playerId'];
      if (senderId is! String || senderId == _myPlayerId) return;
      final vmath.Quaternion? q = _parseQuaternion(msg);
      if (q == null) return;
      _playerOrientations[senderId] = q;
      notifyListeners();
      return;
    }

    if (type == 'hand_reveal') {
      final Object? senderId = msg['playerId'];
      if (senderId is! String || senderId == _myPlayerId) return;
      final List<UnoCard>? cards = _parseCards(msg['cards']);
      if (cards == null) return;
      if (cards.isEmpty) {
        _revealedHands.remove(senderId);
      } else {
        _revealedHands[senderId] = List<UnoCard>.unmodifiable(cards);
      }
      notifyListeners();
      return;
    }

    if (clientGameActions.contains(type)) {
      final Object? senderId = msg['playerId'];
      if (senderId is! String || senderId.isEmpty) return;
      final Map<String, dynamic> payload = Map<String, dynamic>.from(msg)
        ..remove('type')
        ..remove('playerId');
      if (!_disposed) {
        _gameActionController.add(
          GameActionMessage(playerId: senderId, type: type, payload: payload),
        );
      }
    }
  }

  /// Se une a una sala en el servidor relay online usando su código de 6 caracteres.
  Future<bool> connectToOnlineRoom(
    String roomCode, {
    String playerName = 'Jugador',
    String serverUrl = defaultOnlineServerUrl,
  }) async {
    final String normalizedCode = roomCode.trim().toUpperCase();
    if (normalizedCode.isEmpty) return false;

    try {
      await stopService();

      _isHost = false;
      _lastOnlineServerUrl = serverUrl;
      _lastPlayerName = playerName;
      _roomClosedByHost = false;

      final Uri wsUri = _buildWsUri(serverUrl, '/ws', <String, String>{
        'action': 'join',
        'room': normalizedCode,
        'name': playerName,
      });
      final WebSocket socket =
          await WebSocket.connect(wsUri.toString()).timeout(const Duration(seconds: 8));
      socket.pingInterval = heartbeatInterval;
      _clientSocket = socket;

      final Completer<bool> initCompleter = Completer<bool>();
      _attachOnlineClientSocket(socket, normalizedCode, initCompleter: initCompleter);

      final bool ok = await initCompleter.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => false,
      );
      if (!ok) {
        await stopService();
        return false;
      }
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error conectando a sala online $normalizedCode -> $e');
      await stopService();
      return false;
    }
  }

  void _attachOnlineClientSocket(
    WebSocket socket,
    String roomCode, {
    Completer<bool>? initCompleter,
  }) {
    socket.listen(
      (dynamic data) {
        try {
          final Object? decoded = jsonDecode(data as String);
          if (decoded is! Map<String, dynamic>) return;
          final Object? type = decoded['type'];
          if (type is! String) return;

          if (type == 'error' && initCompleter != null && !initCompleter.isCompleted) {
            initCompleter.complete(false);
            return;
          }
          if (type == 'init' && initCompleter != null && !initCompleter.isCompleted) {
            _isOnlineMode = true;
            _isConnected = true;
            _onlineRoomCode = roomCode;
            _handleMessageFromHost(type, decoded);
            initCompleter.complete(true);
            return;
          }
          _handleMessageFromHost(type, decoded);
        } catch (e) {
          debugPrint('Error procesando mensaje del servidor online (cliente): $e');
        }
      },
      onDone: () {
        if (initCompleter != null && !initCompleter.isCompleted) {
          initCompleter.complete(false);
        }
        if (_clientSocket != socket) return;
        _clientSocket = null;
        if (!_roomClosedByHost &&
            !_disposed &&
            _onlineRoomCode != null &&
            _myPlayerId.isNotEmpty &&
            _reconnectDelays.isNotEmpty) {
          unawaited(_attemptOnlineClientReconnect(_reconnectGeneration, _onlineRoomCode!, _myPlayerId));
          return;
        }
        _isConnected = false;
        _isOnlineMode = false;
        _onlineRoomCode = null;
        _gameStarted = false;
        stopMotionSync();
        _emitDisconnection(DisconnectionEvent(
          playerId: _players.isNotEmpty ? _players.first.id : 'host_0',
          playerName: _players.isNotEmpty ? _players.first.name : 'Anfitrión',
          hostLost: true,
        ));
        notifyListeners();
      },
      onError: (_) {
        if (initCompleter != null && !initCompleter.isCompleted) {
          initCompleter.complete(false);
        }
      },
    );
  }

  Future<void> _attemptOnlineClientReconnect(int gen, String roomCode, String playerId) async {
    _isReconnecting = true;
    notifyListeners();

    for (final Duration delay in _reconnectDelays) {
      await Future<void>.delayed(delay);
      if (_disposed || gen != _reconnectGeneration) return;

      WebSocket? socket;
      try {
        final Uri wsUri = _buildWsUri(_lastOnlineServerUrl, '/ws', <String, String>{
          'action': 'resume',
          'room': roomCode,
          'playerId': playerId,
          'name': _lastPlayerName,
        });
        socket = await WebSocket.connect(wsUri.toString()).timeout(const Duration(seconds: 5));
        if (_disposed || gen != _reconnectGeneration) {
          unawaited(socket.close().catchError((_) {}));
          return;
        }
        socket.pingInterval = heartbeatInterval;
        _clientSocket = socket;

        final Completer<bool> initCompleter = Completer<bool>();
        _attachOnlineClientSocket(socket, roomCode, initCompleter: initCompleter);
        final bool ok = await initCompleter.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () => false,
        );
        if (_disposed || gen != _reconnectGeneration) {
          if (_clientSocket == socket) _clientSocket = null;
          unawaited(socket.close().catchError((_) {}));
          return;
        }
        if (ok) {
          _isReconnecting = false;
          _isConnected = true;
          _roomClosedByHost = false;
          notifyListeners();
          return;
        }
        // El servidor rechazó la reanudación (sala cerrada o expirada).
        if (_clientSocket == socket) _clientSocket = null;
        unawaited(socket.close().catchError((_) {}));
        break;
      } catch (e) {
        debugPrint('Reintento cliente online fallido ($roomCode): $e');
        if (socket != null && _clientSocket == socket) {
          _clientSocket = null;
        }
      }
    }

    if (_disposed || gen != _reconnectGeneration) return;
    _isReconnecting = false;
    _isConnected = false;
    _isOnlineMode = false;
    _onlineRoomCode = null;
    _gameStarted = false;
    stopMotionSync();
    _emitDisconnection(DisconnectionEvent(
      playerId: _players.isNotEmpty ? _players.first.id : 'host_0',
      playerName: _players.isNotEmpty ? _players.first.name : 'Anfitrión',
      hostLost: true,
    ));
    notifyListeners();
  }

  /// Consulta las salas abiertas disponibles en el servidor relay online.
  Future<List<DiscoveredRoom>> fetchOnlineRooms({
    String serverUrl = defaultOnlineServerUrl,
  }) async {
    _isFetchingOnlineRooms = true;
    notifyListeners();
    final HttpClient client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final Uri uri = Uri.parse(serverUrl.trim()).resolve('/rooms');
      final HttpClientRequest req = await client.getUrl(uri).timeout(const Duration(seconds: 5));
      final HttpClientResponse res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode != HttpStatus.ok) {
        _onlineRooms = <DiscoveredRoom>[];
        return _onlineRooms;
      }
      final String body = await utf8.decodeStream(res).timeout(const Duration(seconds: 5));
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic> || decoded['rooms'] is! List<dynamic>) {
        _onlineRooms = <DiscoveredRoom>[];
        return _onlineRooms;
      }
      final DateTime now = DateTime.now();
      final List<DiscoveredRoom> parsed = <DiscoveredRoom>[];
      for (final dynamic item in decoded['rooms'] as List<dynamic>) {
        if (item is! Map<String, dynamic>) continue;
        final Object? code = item['roomCode'];
        if (code is! String || code.trim().isEmpty) continue;
        final String cleanCode = code.trim().toUpperCase();
        parsed.add(DiscoveredRoom(
          roomName: item['roomName'] is String && (item['roomName'] as String).trim().isNotEmpty
              ? (item['roomName'] as String).trim()
              : 'Sala $cleanCode',
          hostName: item['hostName'] is String && (item['hostName'] as String).trim().isNotEmpty
              ? (item['hostName'] as String).trim()
              : 'Anfitrión',
          hostIp: cleanCode,
          port: 0,
          playerCount: item['playerCount'] is int ? item['playerCount'] as int : 1,
          lastSeen: now,
          roomCode: cleanCode,
          isOnline: true,
        ));
      }
      _onlineRooms = parsed;
      return _onlineRooms;
    } catch (e) {
      debugPrint('Error consultando salas online: $e');
      _onlineRooms = <DiscoveredRoom>[];
      return _onlineRooms;
    } finally {
      client.close(force: true);
      _isFetchingOnlineRooms = false;
      notifyListeners();
    }
  }

  /// Largo máximo del nombre que un cliente puede enviar al unirse.
  static const int maxNameLength = 20;

  /// Punto de entrada de todos los mensajes. [fromClientId] solo viene cuando
  /// el host recibe desde el socket de un cliente.
  void _processReceivedMessage(String jsonStr, {String? fromClientId}) {
    try {
      final Object? decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) return;
      final Object? type = decoded['type'];
      if (type is! String) return;

      if (fromClientId != null) {
        if (_isHost) _handleMessageFromClient(type, decoded, fromClientId);
      } else if (!_isHost) {
        _handleMessageFromHost(type, decoded);
      }
    } catch (e) {
      debugPrint('Error procesando mensaje JSON: $e');
    }
  }

  /// Host: un cliente solo puede enviar su nombre ('join') y su movimiento ('motion').
  /// Cualquier otro tipo (init, room_state, start_game...) se ignora: solo el host los emite.
  void _handleMessageFromClient(String type, Map<String, dynamic> msg, String clientId) {
    if (type == 'join') {
      final String? name = _sanitizeName(msg['name']);
      if (name == null) return;
      for (final PlayerInfo p in _players) {
        if (p.id == clientId) p.name = name;
      }
      _broadcastRoomState();
      notifyListeners();
    } else if (type == 'ready') {
      final Object? rawReady = msg['isReady'];
      if (rawReady is! bool) return;
      for (final PlayerInfo p in _players) {
        if (p.id == clientId) p.isReady = rawReady;
      }
      _broadcastRoomState();
      notifyListeners();
    } else if (type == 'motion') {
      // El remitente es siempre el dueño del socket, nunca el 'playerId' que diga el mensaje.
      final vmath.Quaternion? q = _parseQuaternion(msg);
      if (q == null) return;
      _playerOrientations[clientId] = q;
      _broadcastToClients(jsonEncode(_motionPayload(clientId, q)), excludeSenderId: clientId);
      notifyListeners();
    } else if (type == 'hand_reveal') {
      final List<UnoCard>? cards = _parseCards(msg['cards']);
      if (cards == null) return;
      if (cards.isEmpty) {
        _revealedHands.remove(clientId);
      } else {
        _revealedHands[clientId] = List<UnoCard>.unmodifiable(cards);
      }
      final Map<String, dynamic> payload = <String, dynamic>{
        'type': 'hand_reveal',
        'playerId': clientId,
        'cards': cards.map((UnoCard c) => c.toJson()).toList(),
      };
      _broadcastToClients(jsonEncode(payload), excludeSenderId: clientId);
      notifyListeners();
    } else if (clientGameActions.contains(type)) {
      // RF-29: acciones del juego hacia el host autoritativo (identidad ligada al socket).
      final Map<String, dynamic> payload = Map<String, dynamic>.from(msg)
        ..remove('type')
        ..remove('playerId');
      if (!_disposed) {
        _gameActionController.add(
          GameActionMessage(playerId: clientId, type: type, payload: payload),
        );
      }
    }
  }

  /// Cliente: mensajes que solo el host puede enviar.
  void _handleMessageFromHost(String type, Map<String, dynamic> msg) {
    if (type == 'init') {
      _myPlayerId = msg['playerId'] as String;
      _mySeatIndex = msg['seatIndex'] as int;
      _updatePlayersFromList(msg['players'] as List<dynamic>);
    } else if (type == 'room_state') {
      _updatePlayersFromList(msg['players'] as List<dynamic>);
    } else if (type == 'jugador_desconectado') {
      // RF-31: el host avisa que un jugador salió o fue reemplazado por un bot.
      final Object? id = msg['playerId'];
      final Object? name = msg['name'];
      if (id is! String || name is! String) return;
      final bool replacedByBot = msg['replacedByBot'] != false;
      if (replacedByBot) {
        _playerOrientations[id] = vmath.Quaternion.identity();
      } else {
        _playerOrientations.remove(id);
      }
      _revealedHands.remove(id);
      _emitDisconnection(DisconnectionEvent(
        playerId: id,
        playerName: name,
        replacedByBot: replacedByBot,
      ));
      notifyListeners();
    } else if (type == 'room_closed') {
      _roomClosedByHost = true;
    } else if (type == 'start_game') {
      _gameStarted = true;
      notifyListeners();
    } else if (type == 'estado_partida') {
      final GameStateSnapshot? snapshot = GameStateSnapshot.fromJson(msg);
      if (snapshot == null) return;
      _latestGameState = snapshot;
      if (!_disposed) _gameStateController.add(snapshot);
      notifyListeners();
    } else if (type == 'motion') {
      final Object? senderId = msg['playerId'];
      // Ignorar ecos de nuestro propio movimiento: la orientación local es la fuente de verdad.
      if (senderId is! String || senderId == _myPlayerId) return;
      final vmath.Quaternion? q = _parseQuaternion(msg);
      if (q == null) return;
      _playerOrientations[senderId] = q;
      notifyListeners();
    } else if (type == 'hand_reveal') {
      final Object? senderId = msg['playerId'];
      if (senderId is! String || senderId == _myPlayerId) return;
      final List<UnoCard>? cards = _parseCards(msg['cards']);
      if (cards == null) return;
      if (cards.isEmpty) {
        _revealedHands.remove(senderId);
      } else {
        _revealedHands[senderId] = List<UnoCard>.unmodifiable(cards);
      }
      notifyListeners();
    }
  }

  static List<UnoCard>? _parseCards(Object? raw) {
    if (raw is! List || raw.length > 50) return null;
    final List<UnoCard> parsed = <UnoCard>[];
    for (final Object? item in raw) {
      if (item is! Map) return null;
      try {
        parsed.add(UnoCard.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        return null;
      }
    }
    return parsed;
  }

  static String? _sanitizeName(Object? raw) {
    if (raw is! String) return null;
    final String name = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
    if (name.isEmpty) return null;
    return name.length > maxNameLength ? name.substring(0, maxNameLength) : name;
  }

  static vmath.Quaternion? _parseQuaternion(Map<String, dynamic> msg) {
    final List<double> c = <double>[];
    for (final String k in const <String>['x', 'y', 'z', 'w']) {
      final Object? v = msg[k];
      if (v is! num || !v.isFinite) return null;
      c.add(v.toDouble());
    }
    final vmath.Quaternion q = vmath.Quaternion(c[0], c[1], c[2], c[3]);
    if (q.length < 1e-6) return null;
    return q..normalize();
  }

  static Map<String, dynamic> _motionPayload(String playerId, vmath.Quaternion q) => <String, dynamic>{
        'type': 'motion',
        'playerId': playerId,
        'x': q.x,
        'y': q.y,
        'z': q.z,
        'w': q.w,
      };

  void _updatePlayersFromList(List<dynamic> listJson) {
    _players.clear();
    for (final dynamic item in listJson) {
      final PlayerInfo p = PlayerInfo.fromJson(item as Map<String, dynamic>);
      _players.add(p);
      if (!_playerOrientations.containsKey(p.id)) {
        _playerOrientations[p.id] = vmath.Quaternion.identity();
      }
    }
    notifyListeners();
  }

  void sendLocalMotion(vmath.Quaternion q) {
    if (!_isConnected || _myPlayerId.isEmpty) return;

    _playerOrientations[_myPlayerId] = q;

    final DateTime now = DateTime.now();
    final vmath.Quaternion? prev = _lastSentMotion;
    if (prev != null && _lastMotionSentAt != null) {
      final double dot = q.x * prev.x + q.y * prev.y + q.z * prev.z + q.w * prev.w;
      if (dot.abs() > 0.9998 && now.difference(_lastMotionSentAt!).inMilliseconds < 500) {
        return;
      }
    }
    _lastSentMotion = q.clone();
    _lastMotionSentAt = now;

    final String jsonStr = jsonEncode(_motionPayload(_myPlayerId, q));

    if (_isHost) {
      _broadcastToClients(jsonStr);
    } else {
      try {
        _clientSocket?.add(jsonStr);
      } catch (_) {}
    }
  }

  /// RF-29: Envía una acción de juego al host (o la emite localmente si este dispositivo es el host).
  void sendGameAction(
    String type, {
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) {
    if (!_isConnected || _myPlayerId.isEmpty || !clientGameActions.contains(type)) return;
    if (_isHost) {
      if (!_disposed) {
        _gameActionController.add(
          GameActionMessage(
            playerId: _myPlayerId,
            type: type,
            payload: Map<String, dynamic>.from(payload),
          ),
        );
      }
      return;
    }

    final Map<String, dynamic> msg = Map<String, dynamic>.from(payload)..['type'] = type;
    try {
      _clientSocket?.add(jsonEncode(msg));
    } catch (_) {}
  }

  /// RF-29: El host difunde el estado autoritativo de la partida a cada cliente
  /// (enviando a cada jugador su propia mano si se provee [handsByPlayerId]).
  void broadcastGameState(
    GameStateSnapshot state, {
    Map<String, List<Map<String, dynamic>>>? handsByPlayerId,
  }) {
    if (!_isHost) return;
    if (handsByPlayerId != null) {
      _lastHandsByPlayerId = handsByPlayerId;
    }
    final List<Map<String, dynamic>>? hostHand = handsByPlayerId?[_myPlayerId];
    final GameStateSnapshot hostState = hostHand != null ? state.copyWithHand(hostHand) : state;
    _latestGameState = hostState;
    if (!_disposed) _gameStateController.add(hostState);

    if (_isOnlineMode) {
      for (final PlayerInfo p in _players) {
        if (p.id == _myPlayerId || p.isBot) continue;
        final List<Map<String, dynamic>>? clientHand = handsByPlayerId?[p.id];
        final GameStateSnapshot clientState =
            clientHand != null ? state.copyWithHand(clientHand) : state;
        final Map<String, dynamic> payload = clientState.toJson()
          ..['targetPlayerId'] = p.id;
        try {
          _onlineHostSocket?.add(jsonEncode(payload));
        } catch (_) {}
      }
    } else {
      _hostSockets.forEach((String clientId, WebSocket socket) {
        final List<Map<String, dynamic>>? clientHand = handsByPlayerId?[clientId];
        final GameStateSnapshot clientState =
            clientHand != null ? state.copyWithHand(clientHand) : state;
        try {
          socket.add(jsonEncode(clientState.toJson()));
        } catch (_) {}
      });
    }

    // RF-31: si el turno es de un jugador reemplazado por bot, el host juega por él.
    if (handsByPlayerId != null) {
      _scheduleBotTurn(state, handsByPlayerId);
    }
    notifyListeners();
  }

  /// Últimas manos enviadas (solo host): el bot las necesita para elegir su carta.
  Map<String, List<Map<String, dynamic>>>? _lastHandsByPlayerId;

  /// RF-31: si el turno actual es de un bot, programa su jugada. La jugada entra por
  /// el mismo stream [gameActions] que usan los jugadores reales, así el motor de
  /// reglas no tiene que saber si la acción viene de una persona o de un bot.
  void _scheduleBotTurn(GameStateSnapshot state, Map<String, List<Map<String, dynamic>>> hands) {
    _botTurnTimer?.cancel();
    _botTurnTimer = null;
    if (state.winnerId != null) return;

    PlayerInfo? bot;
    for (final PlayerInfo p in _players) {
      if (p.seatIndex == state.currentTurnSeat && p.isBot) bot = p;
    }
    if (bot == null) return;

    final String botId = bot.id;
    final List<Map<String, dynamic>> hand = hands[botId] ?? <Map<String, dynamic>>[];
    final Map<String, dynamic>? top = state.topCard;

    _botTurnTimer = Timer(botTurnDelay, () {
      _botTurnTimer = null;
      if (_disposed || !_isHost || !isBotPlayer(botId)) return;
      final GameActionMessage action = chooseBotAction(botId, hand, top);
      _gameActionController.add(action);
      if (action.type == 'jugar_carta' && hand.length == 2) {
        _gameActionController.add(GameActionMessage(playerId: botId, type: 'cantar_uno'));
      }
    });
  }

  /// RF-31: estrategia simple del bot de reemplazo. Juega la primera carta válida
  /// (mismo color, mismo número/símbolo o comodín); si no tiene, roba.
  /// Si juega un comodín, elige el color que más tiene en la mano.
  static GameActionMessage chooseBotAction(
    String botId,
    List<Map<String, dynamic>> hand,
    Map<String, dynamic>? top,
  ) {
    Map<String, dynamic>? wildCard;
    for (final Map<String, dynamic> card in hand) {
      if (card['color'] == 'wild') {
        wildCard ??= card; // los comodines se guardan para el final
      } else if (_canPlayOn(card, top)) {
        return GameActionMessage(
          playerId: botId,
          type: 'jugar_carta',
          payload: <String, dynamic>{'cardId': card['id']},
        );
      }
    }

    if (wildCard != null) {
      return GameActionMessage(
        playerId: botId,
        type: 'jugar_carta',
        payload: <String, dynamic>{
          'cardId': wildCard['id'],
          'color': _mostCommonColor(hand),
        },
      );
    }

    return GameActionMessage(playerId: botId, type: 'robar_carta');
  }

  static bool _canPlayOn(Map<String, dynamic> card, Map<String, dynamic>? top) {
    if (top == null) return true;
    final Object? topColor = top['chosenColor'] ?? top['color'];
    if (topColor == 'wild') return true;
    if (card['color'] == topColor) return true;
    final Object? type = card['type'];
    if (type == 'number') {
      return top['type'] == 'number' && card['number'] == top['number'];
    }
    return type != null && type == top['type'];
  }

  static String _mostCommonColor(List<Map<String, dynamic>> hand) {
    final Map<String, int> counts = <String, int>{'red': 0, 'blue': 0, 'green': 0, 'yellow': 0};
    for (final Map<String, dynamic> card in hand) {
      final Object? color = card['color'];
      if (color is String && counts.containsKey(color)) {
        counts[color] = counts[color]! + 1;
      }
    }
    String best = 'red';
    counts.forEach((String color, int count) {
      if (count > counts[best]!) best = color;
    });
    return best;
  }

  /// El host le avisa a todos los clientes que la partida comenzó
  void sendStartGame() {
    if (!_isHost) return;
    _gameStarted = true;
    final Map<String, dynamic> payload = <String, dynamic>{'type': 'start_game'};
    _broadcastToClients(jsonEncode(payload));
    notifyListeners();
  }

  /// RF-28: Actualiza y sincroniza si el jugador local está listo en el lobby.
  void sendReady(bool ready) {
    if (_isHost) {
      for (final PlayerInfo p in _players) {
        if (p.id == _myPlayerId) p.isReady = ready;
      }
      _broadcastRoomState();
      notifyListeners();
    } else if (_clientSocket != null) {
      try {
        _clientSocket!.add(jsonEncode(<String, dynamic>{'type': 'ready', 'isReady': ready}));
      } catch (_) {}
    }
  }

  /// Publica (o limpia con lista vacía) la mano actual cuando el jugador voltea su teléfono para mostrarla.
  void sendHandReveal(List<UnoCard> cards) {
    final List<Map<String, dynamic>> serialized = cards.map((UnoCard c) => c.toJson()).toList();
    if (_isHost) {
      if (cards.isEmpty) {
        _revealedHands.remove(_myPlayerId);
      } else {
        _revealedHands[_myPlayerId] = List<UnoCard>.unmodifiable(cards);
      }
      _broadcastToClients(jsonEncode(<String, dynamic>{
        'type': 'hand_reveal',
        'playerId': _myPlayerId,
        'cards': serialized,
      }));
      notifyListeners();
    } else if (_clientSocket != null) {
      try {
        _clientSocket!.add(jsonEncode(<String, dynamic>{
          'type': 'hand_reveal',
          'cards': serialized,
        }));
      } catch (_) {}
    }
  }

  /// RF-29/RF-30: Envía la orientación del celular (cuaternión) 20 veces por segundo.
  /// [leerRotacion] es una función que devuelve la rotación actual del sensor.
  void startMotionSync(vmath.Quaternion Function() leerRotacion) {
    stopMotionSync();
    _syncTimer = Timer.periodic(const Duration(milliseconds: syncIntervalMs), (_) {
      sendLocalMotion(leerRotacion());
    });
  }

  void stopMotionSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _lastSentMotion = null;
    _lastMotionSentAt = null;
  }

  void _broadcastRoomState() {
    final Map<String, dynamic> payload = <String, dynamic>{
      'type': 'room_state',
      'players': _players.map((PlayerInfo p) => p.toJson()).toList(),
    };
    _broadcastToClients(jsonEncode(payload));
  }

  void _broadcastToClients(String message, {String? excludeSenderId}) {
    if (_isOnlineMode) {
      try {
        _onlineHostSocket?.add(message);
      } catch (_) {}
      return;
    }
    _hostSockets.forEach((String clientId, WebSocket socket) {
      if (clientId == excludeSenderId) return;
      try {
        socket.add(message);
      } catch (_) {}
    });
  }

  Future<void> stopService() async {
    _reconnectGeneration++;
    _isReconnecting = false;
    _roomClosedByHost = false;
    stopMotionSync();
    _botTurnTimer?.cancel();
    _botTurnTimer = null;
    _lastHandsByPlayerId = null;
    _stopDiscoveryBeacon();
    stopRoomDiscovery();
    _gameStarted = false;
    _latestGameState = null;

    if (_isHost && !_isOnlineMode) {
      final String closedMsg = jsonEncode(const <String, dynamic>{'type': 'room_closed'});
      for (final WebSocket s in _hostSockets.values) {
        try {
          s.add(closedMsg);
        } catch (_) {}
      }
    }

    final List<WebSocket> sockets = _hostSockets.values.toList();
    _hostSockets.clear();
    for (final WebSocket s in sockets) {
      try {
        await s.close();
      } catch (_) {}
    }

    // Se suelta antes de cerrar para que su onDone sepa que fue una salida voluntaria.
    final WebSocket? onlineHostSocket = _onlineHostSocket;
    _onlineHostSocket = null;
    if (_isHost && _isOnlineMode && onlineHostSocket != null) {
      try {
        onlineHostSocket.add(jsonEncode(const <String, dynamic>{'type': 'room_closed'}));
      } catch (_) {}
    }
    await onlineHostSocket?.close();

    // Se suelta antes de cerrar para que su onDone sepa que fue una salida voluntaria.
    final WebSocket? clientSocket = _clientSocket;
    _clientSocket = null;
    await clientSocket?.close();

    await _server?.close(force: true);
    _server = null;

    _isHost = false;
    _isOnlineMode = false;
    _onlineRoomCode = null;
    _isConnected = false;
    _players.clear();
    _playerOrientations.clear();
    _revealedHands.clear();
    _discoveredRooms.clear();
    notifyListeners();
  }

  /// Las operaciones de red son asíncronas y pueden terminar después de dispose();
  /// en ese caso no se notifica a nadie (evita "used after being disposed").
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stopService();
    _gameActionController.close();
    _gameStateController.close();
    _disconnectionController.close();
    super.dispose();
  }
}
