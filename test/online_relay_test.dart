import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/models/card_model.dart';
import 'package:uno_game/services/lan_network_service.dart';
import 'package:uno_game/viewmodels/lobby_viewmodel.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió en $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Servidor relay mínimo en Dart para probar el flujo online de [LanNetworkService] sin red externa.
class _MockOnlineRelayServer {
  late final HttpServer _httpServer;
  WebSocket? _hostSocket;
  final Map<String, WebSocket> _clientSockets = <String, WebSocket>{};
  final List<Map<String, dynamic>> _players = <Map<String, dynamic>>[];
  bool _gameStarted = false;
  int _nextClientNum = 1;
  final String _roomCode = 'UNO123';

  String get httpUrl => 'http://127.0.0.1:${_httpServer.port}';

  Future<void> start() async {
    _httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _httpServer.listen((HttpRequest req) async {
      if (req.uri.path == '/rooms') {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(<String, dynamic>{
          'rooms': _hostSocket == null || _gameStarted
              ? <dynamic>[]
              : <Map<String, dynamic>>[
                  <String, dynamic>{
                    'roomCode': _roomCode,
                    'roomName': 'Sala Online Test',
                    'hostName': _players.isNotEmpty ? _players.first['name'] : 'Host',
                    'playerCount': _players.length,
                  },
                ],
        }));
        await req.response.close();
        return;
      }

      if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
        final String action = req.uri.queryParameters['action'] ?? '';
        final WebSocket ws = await WebSocketTransformer.upgrade(req);
        if (action == 'create') {
          _handleHost(ws, req.uri.queryParameters['name'] ?? 'Anfitrión');
        } else if (action == 'join') {
          final String room = (req.uri.queryParameters['room'] ?? '').toUpperCase();
          if (room != _roomCode || _hostSocket == null) {
            ws.add(jsonEncode(<String, dynamic>{'type': 'error', 'message': 'Sala no encontrada'}));
            await ws.close();
            return;
          }
          _handleClient(ws, req.uri.queryParameters['name'] ?? 'Jugador');
        } else {
          await ws.close();
        }
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    });
  }

  void _handleHost(WebSocket ws, String hostName) {
    _hostSocket = ws;
    _players
      ..clear()
      ..add(<String, dynamic>{
        'id': 'host_0',
        'name': hostName,
        'seatIndex': 0,
        'isReady': true,
        'isBot': false,
      });

    ws.add(jsonEncode(<String, dynamic>{
      'type': 'room_created',
      'roomCode': _roomCode,
      'playerId': 'host_0',
      'seatIndex': 0,
      'players': _players,
    }));

    ws.listen((dynamic raw) {
      final Map<String, dynamic> msg = jsonDecode(raw as String) as Map<String, dynamic>;
      final String? type = msg['type'] as String?;
      if (type == 'start_game') {
        _gameStarted = true;
      }
      if (type == 'estado_partida' && msg['targetPlayerId'] is String) {
        final String targetId = msg.remove('targetPlayerId') as String;
        _clientSockets[targetId]?.add(jsonEncode(msg));
        return;
      }
      for (final WebSocket c in _clientSockets.values) {
        c.add(jsonEncode(msg));
      }
    }, onDone: () {
      _hostSocket = null;
      for (final WebSocket c in _clientSockets.values) {
        c.close();
      }
      _clientSockets.clear();
    });
  }

  void _handleClient(WebSocket ws, String name) {
    final String clientId = 'player_${_nextClientNum++}';
    final int seat = _players.length;
    _clientSockets[clientId] = ws;
    _players.add(<String, dynamic>{
      'id': clientId,
      'name': name,
      'seatIndex': seat,
      'isReady': false,
      'isBot': false,
    });

    ws.add(jsonEncode(<String, dynamic>{
      'type': 'init',
      'playerId': clientId,
      'seatIndex': seat,
      'players': _players,
    }));

    final String roomState = jsonEncode(<String, dynamic>{
      'type': 'room_state',
      'players': _players,
    });
    _hostSocket?.add(roomState);
    for (final WebSocket c in _clientSockets.values) {
      c.add(roomState);
    }

    ws.listen((dynamic raw) {
      final Map<String, dynamic> msg = jsonDecode(raw as String) as Map<String, dynamic>;
      final String? type = msg['type'] as String?;
      if (type == 'ready') {
        for (final Map<String, dynamic> p in _players) {
          if (p['id'] == clientId) p['isReady'] = msg['isReady'] == true;
        }
        final String updated = jsonEncode(<String, dynamic>{
          'type': 'room_state',
          'players': _players,
        });
        _hostSocket?.add(updated);
        for (final WebSocket c in _clientSockets.values) {
          c.add(updated);
        }
        return;
      }
      if (type == 'motion' || type == 'hand_reveal') {
        msg['playerId'] = clientId;
        final String encoded = jsonEncode(msg);
        _hostSocket?.add(encoded);
        _clientSockets.forEach((String id, WebSocket c) {
          if (id != clientId) c.add(encoded);
        });
        return;
      }
      msg['playerId'] = clientId;
      _hostSocket?.add(jsonEncode(msg));
    }, onDone: () {
      _clientSockets.remove(clientId);
      if (_gameStarted) {
        _hostSocket?.add(jsonEncode(<String, dynamic>{
          'type': 'client_left',
          'playerId': clientId,
        }));
      }
    });
  }

  Future<void> stop() async {
    for (final WebSocket c in _clientSockets.values) {
      await c.close();
    }
    await _hostSocket?.close();
    await _httpServer.close(force: true);
  }
}

void main() {
  late _MockOnlineRelayServer server;
  late LanNetworkService host;
  late LanNetworkService client;

  setUp(() async {
    server = _MockOnlineRelayServer();
    await server.start();
    host = LanNetworkService();
    client = LanNetworkService();
  });

  tearDown(() async {
    await client.stopService();
    await host.stopService();
    await server.stop();
  });

  test('flujo online completo: crear sala, listar /rooms, unirse, estado dirigido y bot al salir', () async {
    final LobbyViewModel hostLobby = LobbyViewModel(netService: host);
    final LobbyViewModel clientLobby = LobbyViewModel(netService: client);

    final String? code = await hostLobby.startOnlineHost('HostOnline', serverUrl: server.httpUrl);
    expect(code, 'UNO123');
    expect(hostLobby.isOnlineMode, isTrue);
    expect(hostLobby.isHost, isTrue);

    final List<DiscoveredRoom> rooms = await clientLobby.fetchOnlineRooms(serverUrl: server.httpUrl);
    expect(rooms.length, 1);
    expect(rooms.first.roomCode, 'UNO123');
    expect(rooms.first.isOnline, isTrue);

    final bool badJoin = await clientLobby.connectToOnlineRoom('BAD999', 'Cliente', serverUrl: server.httpUrl);
    expect(badJoin, isFalse);

    final bool joined = await clientLobby.connectToOnlineRoom('uno123', 'Cliente', serverUrl: server.httpUrl);
    expect(joined, isTrue);
    expect(clientLobby.isOnlineMode, isTrue);
    expect(clientLobby.isHost, isFalse);
    await waitFor(() => hostLobby.players.length == 2 && clientLobby.players.length == 2);

    clientLobby.setReady(true);
    await waitFor(() => hostLobby.allPlayersReady);

    hostLobby.startGame();
    await waitFor(() => clientLobby.gameStarted);

    // Estado dirigido por jugador
    final GameStateSnapshot snap = const GameStateSnapshot(
      hand: <Map<String, dynamic>>[],
      cardCounts: <String, int>{'host_0': 1, 'player_1': 1},
      topCard: <String, dynamic>{'id': 'top', 'color': 'red', 'type': 'number', 'number': 5},
      currentTurnSeat: 1,
      direction: 1,
      sequence: 1,
    );
    hostLobby.broadcastGameState(
      snap,
      handsByPlayerId: <String, List<Map<String, dynamic>>>{
        'host_0': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'h1', 'color': 'blue', 'type': 'number', 'number': 1},
        ],
        'player_1': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'c1', 'color': 'green', 'type': 'number', 'number': 2},
        ],
      },
    );

    await waitFor(() => clientLobby.latestGameState != null);
    expect(clientLobby.latestGameState!.hand.length, 1);
    expect(clientLobby.latestGameState!.hand.first['id'], 'c1');

    // Movimiento y revelación de mano
    client.sendLocalMotion(vmath.Quaternion(0, 0.7071, 0, 0.7071));
    await waitFor(() => hostLobby.playerOrientations['player_1'] != null &&
        hostLobby.playerOrientations['player_1']!.y > 0.5);

    clientLobby.sendHandReveal(const <UnoCard>[
      UnoCard(id: 'c1', color: UnoColor.green, type: UnoType.number, number: 2),
    ]);
    await waitFor(() => hostLobby.revealedHands['player_1']?.length == 1);

    // Desconexión del cliente en plena partida -> host lo reemplaza por bot
    await clientLobby.disconnect();
    await waitFor(() => hostLobby.isBotPlayer('player_1'));

    hostLobby.dispose();
    clientLobby.dispose();
  });
}
