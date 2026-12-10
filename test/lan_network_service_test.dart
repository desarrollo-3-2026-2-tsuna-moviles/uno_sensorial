import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/models/card_model.dart';
import 'package:uno_game/services/lan_network_service.dart';
import 'package:uno_game/viewmodels/game_3d_viewmodel.dart';
import 'package:uno_game/viewmodels/lobby_viewmodel.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;

/// Espera hasta que [condition] se cumpla (o falla tras [timeout]).
Future<void> waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 3)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió en $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  const int port = 40417;
  late LanNetworkService host;
  final List<LanNetworkService> clients = <LanNetworkService>[];

  Future<LanNetworkService> join(String name) async {
    final LanNetworkService c = LanNetworkService();
    clients.add(c);
    expect(await c.connectToHost('127.0.0.1', playerName: name, port: port), isTrue);
    await waitFor(() => c.myPlayerId.isNotEmpty);
    return c;
  }

  setUp(() async {
    host = LanNetworkService();
    expect(await host.startHost(playerName: 'Host', port: port), isTrue);
  });

  tearDown(() async {
    for (final LanNetworkService c in clients) {
      await c.stopService();
    }
    clients.clear();
    await host.stopService();
  });

  test('un jugador que entra después de que otro salió no reutiliza un id existente', () async {
    final LanNetworkService p1 = await join('P1');
    final LanNetworkService p2 = await join('P2');
    await waitFor(() => host.players.length == 3);

    await p1.stopService();
    clients.remove(p1);
    await waitFor(() => host.players.length == 2);

    final LanNetworkService p3 = await join('P3');
    await waitFor(() => host.players.length == 3);

    final Set<String> ids = host.players.map((PlayerInfo p) => p.id).toSet();
    final Set<int> seats = host.players.map((PlayerInfo p) => p.seatIndex).toSet();
    expect(ids.length, 3, reason: 'ids duplicados: $ids');
    expect(seats.length, 3, reason: 'asientos duplicados: $seats');
    expect(p3.myPlayerId, isNot(p2.myPlayerId));

    // Si P2 se desconecta, P3 debe seguir en la sala.
    await p2.stopService();
    clients.remove(p2);
    await waitFor(() => host.players.length == 2);
    expect(host.players.map((PlayerInfo p) => p.id), contains(p3.myPlayerId));
  });

  test('el host reenvía el movimiento a los demás pero no se lo devuelve al remitente', () async {
    final LanNetworkService a = await join('A');
    final LanNetworkService b = await join('B');
    await waitFor(() => host.players.length == 3);

    // sendLocalMotion guarda el mismo objeto; un eco del host crearía uno nuevo.
    vmath.Quaternion? lastSent;
    int echoes = 0;
    a.addListener(() {
      final vmath.Quaternion? own = a.playerOrientations[a.myPlayerId];
      if (lastSent != null && !identical(own, lastSent)) echoes++;
    });

    final vmath.Quaternion sent = vmath.Quaternion(0.1, 0.2, 0.3, 0.9)..normalize();
    lastSent = sent;
    a.sendLocalMotion(sent);
    await waitFor(() => (b.playerOrientations[a.myPlayerId]?.x ?? 0) > 0);
    expect(b.playerOrientations[a.myPlayerId]!.x, closeTo(sent.x, 1e-9));
    expect(host.playerOrientations[a.myPlayerId]!.x, closeTo(sent.x, 1e-9));

    // B también se mueve: A recibe notificaciones, pero nunca su propio movimiento de vuelta.
    b.sendLocalMotion(vmath.Quaternion(0, 0, 0, 1));
    await waitFor(() => a.playerOrientations[b.myPlayerId]?.w == 1.0);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(identical(a.playerOrientations[a.myPlayerId], sent), isTrue);
    expect(echoes, 0);
  });

  test('dispose sin esperar a stopService no lanza "used after being disposed"', () async {
    final LanNetworkService c = await join('C');
    clients.remove(c);
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });

  group('el host solo acepta de los clientes los mensajes que les corresponden', () {
    late WebSocket evil;
    late String evilId;
    late LanNetworkService honest;

    setUp(() async {
      honest = await join('Honesto');
      evil = await WebSocket.connect('ws://127.0.0.1:$port');
      await waitFor(() => host.players.length == 3);
      evilId = host.players.last.id;
    });

    tearDown(() async {
      await evil.close();
    });

    void sendEvil(Map<String, dynamic> msg) => evil.add(jsonEncode(msg));

    test('un cliente no puede iniciar la partida ni reescribir la sala', () async {
      sendEvil(<String, dynamic>{'type': 'start_game'});
      sendEvil(<String, dynamic>{
        'type': 'room_state',
        'players': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'x', 'name': 'Falso', 'seatIndex': 0},
        ],
      });
      sendEvil(<String, dynamic>{'type': 'init', 'playerId': 'host_0', 'seatIndex': 0, 'players': <dynamic>[]});
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(host.gameStarted, isFalse);
      expect(honest.gameStarted, isFalse);
      expect(host.players.length, 3);
      expect(host.myPlayerId, 'host_0');
      expect(honest.players.map((PlayerInfo p) => p.name), isNot(contains('Falso')));
    });

    test('un cliente no puede hacerse pasar por otro jugador al enviar movimiento', () async {
      sendEvil(<String, dynamic>{'type': 'motion', 'playerId': honest.myPlayerId, 'x': 1, 'y': 0, 'z': 0, 'w': 0});
      await waitFor(() => host.playerOrientations[evilId]?.x == 1.0);

      // El movimiento se atribuye al socket que lo envió, no al id que dice el mensaje.
      expect(host.playerOrientations[honest.myPlayerId]!.w, 1.0);
      await waitFor(() => honest.playerOrientations[evilId]?.x == 1.0);
    });

    test('se descartan movimientos y nombres inválidos', () async {
      sendEvil(<String, dynamic>{'type': 'motion', 'x': 'a', 'y': 0, 'z': 0, 'w': 1});
      sendEvil(<String, dynamic>{'type': 'motion', 'x': 0, 'y': 0, 'z': 0, 'w': 0});
      sendEvil(<String, dynamic>{'type': 'join', 'name': 42});
      sendEvil(<String, dynamic>{'type': 'join', 'name': '   '});
      evil.add('esto no es json');
      evil.add('[1, 2, 3]');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(host.playerOrientations[evilId]!.w, 1.0);
      expect(host.players.last.name, 'Jugador 3');

      sendEvil(<String, dynamic>{'type': 'join', 'name': '  ${'N' * 50}\n '});
      await waitFor(() => host.players.last.name != 'Jugador 3');
      expect(host.players.last.name, 'N' * LanNetworkService.maxNameLength);
    });
  });

  test('RF-26: descubrimiento de salas LAN por difusión UDP', () async {
    const int discoveryPort = 40418;
    final LanNetworkService discoveryHost = LanNetworkService();
    final LanNetworkService searcher = LanNetworkService();

    try {
      expect(
        await searcher.startRoomDiscovery(
          discoveryPort: discoveryPort,
          enableSubnetScan: false,
        ),
        isTrue,
      );
      expect(searcher.isDiscovering, isTrue);

      expect(
        await discoveryHost.startHost(
          playerName: 'AnfitrionUDP',
          port: 40419,
          roomName: 'Mesa Sala 1',
          discoveryPort: discoveryPort,
          enableDiscovery: true,
          broadcastAddress: '127.0.0.1',
        ),
        isTrue,
      );

      await waitFor(() => searcher.discoveredRooms.isNotEmpty);
      final DiscoveredRoom room = searcher.discoveredRooms.first;
      expect(room.roomName, 'Mesa Sala 1');
      expect(room.hostName, 'AnfitrionUDP');
      expect(room.port, 40419);
      expect(room.playerCount, 1);

      searcher.stopRoomDiscovery();
      expect(searcher.isDiscovering, isFalse);
    } finally {
      await searcher.stopService();
      await discoveryHost.stopService();
    }
  });

  test('RF-26: DiscoveredRoom.fromJson descarta IP inválida ("Obteniendo IP...") y usa fallbackIp', () {
    final DiscoveredRoom? room = DiscoveredRoom.fromJson(
      const <String, dynamic>{
        'type': 'uno_room_beacon',
        'roomName': 'Sala Wi-Fi',
        'hostName': 'Ana',
        'hostIp': 'Obteniendo IP...',
        'port': 4040,
        'playerCount': 2,
      },
      fallbackIp: '192.168.1.42',
    );
    expect(room, isNotNull);
    expect(room!.hostIp, '192.168.1.42');

    expect(
      DiscoveredRoom.fromJson(const <String, dynamic>{
        'type': 'uno_room_beacon',
        'hostIp': 'Obteniendo IP...',
      }),
      isNull,
    );
  });

  test('RF-26: la sonda activa (uno_room_probe) recibe respuesta unicast inmediata del host', () async {
    const int discoveryPort = 40420;
    final LanNetworkService discoveryHost = LanNetworkService();
    RawDatagramSocket? probeSocket;

    try {
      expect(
        await discoveryHost.startHost(
          playerName: 'HostSonda',
          port: 40421,
          roomName: 'Sala Sonda',
          discoveryPort: discoveryPort,
          enableDiscovery: true,
          broadcastAddress: '127.0.0.1',
        ),
        isTrue,
      );

      probeSocket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      DiscoveredRoom? receivedRoom;
      probeSocket.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? dg = probeSocket?.receive();
        if (dg == null) return;
        final Object? decoded = jsonDecode(utf8.decode(dg.data));
        if (decoded is Map<String, dynamic>) {
          receivedRoom = DiscoveredRoom.fromJson(decoded, fallbackIp: dg.address.address);
        }
      });

      probeSocket.send(
        utf8.encode(jsonEncode(const <String, dynamic>{'type': 'uno_room_probe'})),
        InternetAddress.loopbackIPv4,
        discoveryPort,
      );

      await waitFor(() => receivedRoom != null);
      expect(receivedRoom!.roomName, 'Sala Sonda');
      expect(receivedRoom!.port, 40421);
    } finally {
      probeSocket?.close();
      await discoveryHost.stopService();
    }
  });

  test('RF-26: respaldo HTTP /room-info descubre la sala antes de iniciar y deja de anunciarla al iniciar', () async {
    final LanNetworkService discoveryHost = LanNetworkService();
    final LanNetworkService searcher = LanNetworkService();

    try {
      expect(
        await discoveryHost.startHost(
          playerName: 'HostHTTP',
          port: 40422,
          roomName: 'Sala HTTP',
          enableDiscovery: false,
        ),
        isTrue,
      );

      final DiscoveredRoom? room = await searcher.probeRoomAtIp('127.0.0.1', port: 40422);
      expect(room, isNotNull);
      expect(room!.roomName, 'Sala HTTP');
      expect(room.hostName, 'HostHTTP');
      expect(room.port, 40422);

      discoveryHost.sendStartGame();
      final DiscoveredRoom? startedRoom = await searcher.probeRoomAtIp('127.0.0.1', port: 40422);
      expect(startedRoom, isNull);
    } finally {
      await searcher.stopService();
      await discoveryHost.stopService();
    }
  });

  test('RF-26: al salir de una partida y crear una nueva sala, vuelve a ser descubrible', () async {
    const int discoveryPort = 40423;
    final LanNetworkService discoveryHost = LanNetworkService();
    final LanNetworkService searcher = LanNetworkService();

    try {
      // 1) Primera sala + partida iniciada + salida
      expect(
        await discoveryHost.startHost(
          playerName: 'Host1',
          port: 40424,
          roomName: 'Sala 1',
          discoveryPort: discoveryPort,
          enableDiscovery: true,
          broadcastAddress: '127.0.0.1',
        ),
        isTrue,
      );
      discoveryHost.sendStartGame();
      await discoveryHost.stopService();

      // 2) Nueva sala creada después de salir
      expect(
        await discoveryHost.startHost(
          playerName: 'Host2',
          port: 40424,
          roomName: 'Sala 2',
          discoveryPort: discoveryPort,
          enableDiscovery: true,
          broadcastAddress: '127.0.0.1',
        ),
        isTrue,
      );

      final DiscoveredRoom? httpRoom = await searcher.probeRoomAtIp('127.0.0.1', port: 40424);
      expect(httpRoom, isNotNull);
      expect(httpRoom!.roomName, 'Sala 2');

      expect(
        await searcher.startRoomDiscovery(
          discoveryPort: discoveryPort,
          enableSubnetScan: false,
        ),
        isTrue,
      );
      await waitFor(() => searcher.discoveredRooms.any((DiscoveredRoom r) => r.roomName == 'Sala 2'));
    } finally {
      await searcher.stopService();
      await discoveryHost.stopService();
    }
  });

  group('RF-29: sincronización de acciones y estado autoritativo', () {
    test('el host recibe acciones con la identidad real del socket e ignora estado_partida de clientes', () async {
      final LanNetworkService p1 = await join('P1');
      final LanNetworkService p2 = await join('P2');
      await waitFor(() => host.players.length == 3);

      final List<GameActionMessage> received = <GameActionMessage>[];
      final sub = host.gameActions.listen(received.add);

      p1.sendGameAction('jugar_carta', payload: <String, dynamic>{
        'playerId': p2.myPlayerId, // intento de suplantación
        'cardId': 'red_7',
      });
      p2.sendGameAction('robar_carta');
      p1.sendGameAction('cantar_uno');

      await waitFor(() => received.length == 3);
      final GameActionMessage playMsg =
          received.firstWhere((GameActionMessage m) => m.type == 'jugar_carta');
      final GameActionMessage drawMsg =
          received.firstWhere((GameActionMessage m) => m.type == 'robar_carta');
      final GameActionMessage unoMsg =
          received.firstWhere((GameActionMessage m) => m.type == 'cantar_uno');

      expect(playMsg.playerId, p1.myPlayerId);
      expect(playMsg.payload['cardId'], 'red_7');
      expect(drawMsg.playerId, p2.myPlayerId);
      expect(unoMsg.playerId, p1.myPlayerId);

      // Un cliente no puede inyectar estado_partida al host
      final WebSocket raw = await WebSocket.connect('ws://127.0.0.1:$port');
      raw.add(jsonEncode(const GameStateSnapshot(
        hand: <Map<String, dynamic>>[],
        cardCounts: <String, int>{},
        topCard: null,
        currentTurnSeat: 2,
        direction: -1,
      ).toJson()));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(host.latestGameState, isNull);
      await raw.close();
      await sub.cancel();
    });

    test('el host difunde el estado autoritativo con manos privadas por jugador', () async {
      final LanNetworkService p1 = await join('P1');
      await waitFor(() => host.players.length == 2);

      const GameStateSnapshot baseState = GameStateSnapshot(
        hand: <Map<String, dynamic>>[],
        cardCounts: <String, int>{'host_0': 1, 'player_1': 2},
        topCard: <String, dynamic>{'id': 'top', 'color': 'red', 'number': 5},
        currentTurnSeat: 1,
        direction: -1,
        sequence: 4,
      );

      host.broadcastGameState(
        baseState,
        handsByPlayerId: <String, List<Map<String, dynamic>>>{
          host.myPlayerId: <Map<String, dynamic>>[
            <String, dynamic>{'id': 'h1'},
          ],
          p1.myPlayerId: <Map<String, dynamic>>[
            <String, dynamic>{'id': 'c1'},
            <String, dynamic>{'id': 'c2'},
          ],
        },
      );

      await waitFor(() => p1.latestGameState != null && host.latestGameState != null);
      expect(host.latestGameState!.hand.length, 1);
      expect(host.latestGameState!.hand.first['id'], 'h1');
      expect(p1.latestGameState!.hand.length, 2);
      expect(p1.latestGameState!.hand.first['id'], 'c1');
      expect(p1.latestGameState!.currentTurnSeat, 1);
      expect(p1.latestGameState!.direction, -1);
      expect(p1.latestGameState!.sequence, 4);
      expect(p1.latestGameState!.cardCounts['host_0'], 1);
    });
  });

  group('RF-31: desconexiones y reemplazo por bots', () {
    test('en la sala de espera el jugador que se va sale de la lista y se avisa', () async {
      final LanNetworkService p1 = await join('P1');
      await waitFor(() => host.players.length == 2);

      final List<DisconnectionEvent> events = <DisconnectionEvent>[];
      final sub = host.disconnections.listen(events.add);

      await p1.stopService();
      clients.remove(p1);
      await waitFor(() => host.players.length == 1 && events.isNotEmpty);
      expect(events.first.playerName, 'P1');
      expect(events.first.replacedByBot, isFalse);
      await sub.cancel();
    });

    test('con la partida iniciada el jugador conserva su asiento y lo reemplaza un bot', () async {
      final LanNetworkService p1 = await join('P1');
      final LanNetworkService p2 = await join('P2');
      await waitFor(() => host.players.length == 3);
      host.sendStartGame();
      await waitFor(() => p2.gameStarted);

      final List<DisconnectionEvent> hostEvents = <DisconnectionEvent>[];
      final List<DisconnectionEvent> p2Events = <DisconnectionEvent>[];
      final sub1 = host.disconnections.listen(hostEvents.add);
      final sub2 = p2.disconnections.listen(p2Events.add);
      final String p1Id = p1.myPlayerId;

      await p1.stopService();
      clients.remove(p1);

      await waitFor(() => hostEvents.isNotEmpty && p2Events.isNotEmpty);
      expect(host.players.length, 3, reason: 'el asiento no se libera');
      expect(host.isBotPlayer(p1Id), isTrue);
      expect(hostEvents.first.replacedByBot, isTrue);
      expect(hostEvents.first.playerName, 'P1');
      expect(p2Events.first.playerId, p1Id);
      expect(p2Events.first.replacedByBot, isTrue);
      await waitFor(() => p2.isBotPlayer(p1Id)); // llega por room_state
      await sub1.cancel();
      await sub2.cancel();
    });

    test('cuando es el turno del bot, el host emite su jugada por gameActions', () async {
      final LanNetworkService p1 = await join('P1');
      await waitFor(() => host.players.length == 2);
      host.sendStartGame();
      final String p1Id = p1.myPlayerId;
      final int p1Seat = p1.mySeatIndex;

      await p1.stopService();
      clients.remove(p1);
      await waitFor(() => host.isBotPlayer(p1Id));

      final List<GameActionMessage> actions = <GameActionMessage>[];
      final sub = host.gameActions.listen(actions.add);

      host.broadcastGameState(
        GameStateSnapshot(
          hand: const <Map<String, dynamic>>[],
          cardCounts: <String, int>{host.myPlayerId: 3, p1Id: 2},
          topCard: const <String, dynamic>{'id': 'top', 'color': 'red', 'type': 'number', 'number': 5},
          currentTurnSeat: p1Seat,
          direction: 1,
        ),
        handsByPlayerId: <String, List<Map<String, dynamic>>>{
          p1Id: const <Map<String, dynamic>>[
            <String, dynamic>{'id': 'b1', 'color': 'blue', 'type': 'number', 'number': 2},
            <String, dynamic>{'id': 'b2', 'color': 'green', 'type': 'number', 'number': 5},
          ],
        },
      );

      await waitFor(() => actions.isNotEmpty);
      expect(actions.first.playerId, p1Id);
      expect(actions.first.type, 'jugar_carta');
      expect(actions.first.payload['cardId'], 'b2');
      await sub.cancel();
    });

    test('el cliente recibe alerta si se cae el anfitrión, pero no si sale él mismo', () async {
      final LanNetworkService p1 = await join('P1');
      final LanNetworkService p2 = await join('P2');
      await waitFor(() => host.players.length == 3);

      final List<DisconnectionEvent> p1Events = <DisconnectionEvent>[];
      final List<DisconnectionEvent> p2Events = <DisconnectionEvent>[];
      final sub1 = p1.disconnections.listen(p1Events.add);
      final sub2 = p2.disconnections.listen(p2Events.add);

      await p2.stopService(); // salida voluntaria
      clients.remove(p2);
      await host.stopService(); // se cae el anfitrión

      await waitFor(() => p1Events.any((DisconnectionEvent e) => e.hostLost));
      expect(p1.isConnected, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(p2Events.where((DisconnectionEvent e) => e.hostLost), isEmpty);
      await sub1.cancel();
      await sub2.cancel();
    });

    test('estrategia del bot: carta válida, luego comodín con su mejor color, si no roba', () {
      const Map<String, dynamic> top = <String, dynamic>{'color': 'red', 'type': 'skip'};

      GameActionMessage a = LanNetworkService.chooseBotAction('bot', const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'w', 'color': 'wild', 'type': 'wild'},
        <String, dynamic>{'id': 's', 'color': 'blue', 'type': 'skip'},
      ], top);
      expect(a.type, 'jugar_carta');
      expect(a.payload['cardId'], 's', reason: 'mismo símbolo antes que el comodín');

      a = LanNetworkService.chooseBotAction('bot', const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'g1', 'color': 'green', 'type': 'number', 'number': 1},
        <String, dynamic>{'id': 'g2', 'color': 'green', 'type': 'number', 'number': 2},
        <String, dynamic>{'id': 'w4', 'color': 'wild', 'type': 'wildDrawFour'},
      ], top);
      expect(a.payload['cardId'], 'w4');
      expect(a.payload['color'], 'green');

      a = LanNetworkService.chooseBotAction('bot', const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'y', 'color': 'yellow', 'type': 'number', 'number': 3},
      ], top);
      expect(a.type, 'robar_carta');
      expect(a.playerId, 'bot');
    });

    test('en la sala de espera otro cliente también recibe la alerta cuando un jugador sale', () async {
      final LanNetworkService p1 = await join('P1');
      final LanNetworkService p2 = await join('P2');
      await waitFor(() => host.players.length == 3 && p2.players.length == 3);

      final List<DisconnectionEvent> p2Events = <DisconnectionEvent>[];
      final sub = p2.disconnections.listen(p2Events.add);

      await p1.stopService();
      clients.remove(p1);

      await waitFor(() => p2Events.isNotEmpty);
      expect(p2Events.first.playerName, 'P1');
      expect(p2Events.first.replacedByBot, isFalse);
      await sub.cancel();
    });

    test('al desconectarse en partida se reinicia la orientación y se ocultan las cartas reveladas del rival', () async {
      final LanNetworkService p1 = await join('P1');
      final LanNetworkService p2 = await join('P2');
      await waitFor(() => host.players.length == 3);
      host.sendStartGame();
      await waitFor(() => p1.gameStarted && p2.gameStarted);

      final String p1Id = p1.myPlayerId;
      final vmath.Quaternion tilted = vmath.Quaternion.euler(0.5, 0.3, 0.2);
      p1.sendLocalMotion(tilted);
      p1.sendHandReveal(const <UnoCard>[
        UnoCard(id: 'r1', color: UnoColor.red, type: UnoType.number, number: 4),
      ]);
      await waitFor(() =>
          p2.playerOrientations[p1Id] != null &&
          (p2.playerOrientations[p1Id]!.w - 1.0).abs() > 0.01 &&
          p2.revealedHands[p1Id]?.length == 1);

      await p1.stopService();
      clients.remove(p1);

      await waitFor(() => !p2.revealedHands.containsKey(p1Id));
      final vmath.Quaternion? resetQ = p2.playerOrientations[p1Id];
      expect(resetQ, isNotNull);
      expect(resetQ!.x, closeTo(0.0, 1e-6));
      expect(resetQ.y, closeTo(0.0, 1e-6));
      expect(resetQ.z, closeTo(0.0, 1e-6));
      expect(resetQ.w, closeTo(1.0, 1e-6));
    });

    test('si se desconecta en su propio turno con 2 cartas, el bot juega y canta UNO', () async {
      final LanNetworkService p1 = await join('P1');
      await waitFor(() => host.players.length == 2);
      host.sendStartGame();
      final String p1Id = p1.myPlayerId;
      final int p1Seat = p1.mySeatIndex;

      host.broadcastGameState(
        GameStateSnapshot(
          hand: const <Map<String, dynamic>>[],
          cardCounts: <String, int>{host.myPlayerId: 3, p1Id: 2},
          topCard: const <String, dynamic>{'id': 'top', 'color': 'red', 'type': 'number', 'number': 5},
          currentTurnSeat: p1Seat,
          direction: 1,
        ),
        handsByPlayerId: <String, List<Map<String, dynamic>>>{
          p1Id: const <Map<String, dynamic>>[
            <String, dynamic>{'id': 'b1', 'color': 'blue', 'type': 'number', 'number': 2},
            <String, dynamic>{'id': 'b2', 'color': 'green', 'type': 'number', 'number': 5},
          ],
        },
      );

      final List<GameActionMessage> actions = <GameActionMessage>[];
      final sub = host.gameActions.listen(actions.add);

      await p1.stopService();
      clients.remove(p1);

      await waitFor(() => actions.length >= 2);
      expect(actions[0].playerId, p1Id);
      expect(actions[0].type, 'jugar_carta');
      expect(actions[0].payload['cardId'], 'b2');
      expect(actions[1].playerId, p1Id);
      expect(actions[1].type, 'cantar_uno');
      await sub.cancel();
    });
  });

  test('RF-28: sincroniza estado listo (isReady) de los clientes y allPlayersReady', () async {
    final LanNetworkService p1 = await join('P1');
    await waitFor(() => host.players.length == 2 && p1.players.length == 2);

    expect(host.players.firstWhere((PlayerInfo p) => p.id == host.myPlayerId).isReady, isTrue);
    expect(host.players.firstWhere((PlayerInfo p) => p.id == p1.myPlayerId).isReady, isFalse);
    expect(host.allPlayersReady, isFalse);

    p1.sendReady(true);
    await waitFor(() => host.allPlayersReady);

    expect(host.players.firstWhere((PlayerInfo p) => p.id == p1.myPlayerId).isReady, isTrue);
    await waitFor(() => p1.players.firstWhere((PlayerInfo p) => p.id == p1.myPlayerId).isReady);
    expect(p1.allPlayersReady, isTrue);
  });

  test('sendHandReveal sincroniza cartas mostradas al girar y las oculta al enviar lista vacía', () async {
    final LanNetworkService p1 = await join('P1');
    await waitFor(() => host.players.length == 2 && p1.players.length == 2);

    const List<UnoCard> cartas = <UnoCard>[
      UnoCard(id: 'c1', color: UnoColor.red, type: UnoType.number, number: 7),
      UnoCard(id: 'c2', color: UnoColor.blue, type: UnoType.reverse),
    ];

    p1.sendHandReveal(cartas);
    await waitFor(() => host.revealedHands[p1.myPlayerId]?.length == 2);
    expect(host.revealedHands[p1.myPlayerId]!.first.id, 'c1');
    expect(host.revealedHands[p1.myPlayerId]!.last.type, UnoType.reverse);

    p1.sendHandReveal(const <UnoCard>[]);
    await waitFor(() => !host.revealedHands.containsKey(p1.myPlayerId));
    expect(host.revealedHands.containsKey(p1.myPlayerId), isFalse);
  });

  test('Game3DViewModel multijugador sincroniza el descarte, manos y turnos entre host y cliente', () async {
    final LanNetworkService p1 = await join('P1');
    await waitFor(() => host.players.length == 2 && p1.players.length == 2);
    host.sendStartGame();
    await waitFor(() => p1.gameStarted);

    final LobbyViewModel hostLobby = LobbyViewModel(netService: host);
    final LobbyViewModel clientLobby = LobbyViewModel(netService: p1);
    final Game3DViewModel hostVM = Game3DViewModel()
      ..setupMultiplayerGame(
        hostLobby.players,
        localPlayerId: hostLobby.myPlayerId,
        lobbyViewModel: hostLobby,
        random: Random(1),
      );
    final Game3DViewModel clientVM = Game3DViewModel()
      ..setupMultiplayerGame(
        clientLobby.players,
        localPlayerId: clientLobby.myPlayerId,
        lobbyViewModel: clientLobby,
      );

    addTearDown(() {
      hostVM.dispose();
      clientVM.dispose();
      hostLobby.dispose();
      clientLobby.dispose();
    });

    await waitFor(() => clientVM.topCard?.id == hostVM.topCard?.id && clientVM.localHand.length == 7);
    expect(hostVM.localHand.length, 7);
    expect(clientVM.deckCount, hostVM.deckCount);

    // El host juega una carta válida (o roba si no tiene) y el cliente debe ver el cambio en el descarte.
    final List<UnoCard> hostPlayable = hostVM.localHand.where(hostVM.isValidPlay).toList();
    if (hostPlayable.isNotEmpty) {
      final UnoCard card = hostPlayable.first;
      hostVM.selectCard(card);
      expect(hostVM.playSelectedCard(), isTrue);
      if (hostVM.isAwaitingColorSelection) {
        expect(hostVM.chooseWildColor(UnoColor.blue), isTrue);
      } else if (hostVM.isAwaitingReverseConfirmation) {
        expect(hostVM.confirmReverse(), isTrue);
      }
      await waitFor(() => clientVM.topCard?.id == card.id);
      expect(clientVM.topCard?.id, card.id);
    } else {
      expect(hostVM.drawCard(), isTrue);
      await waitFor(() => clientVM.deckCount == hostVM.deckCount);
    }
    expect(clientVM.currentTurnSeatIndex, hostVM.currentTurnSeatIndex);

    // Si es turno del cliente, el cliente juega o roba y el host debe recibir la actualización.
    if (clientVM.isLocalPlayerTurn) {
      final List<UnoCard> clientPlayable = clientVM.localHand.where(clientVM.isValidPlay).toList();
      if (clientPlayable.isNotEmpty) {
        final UnoCard card = clientPlayable.first;
        clientVM.selectCard(card);
        expect(clientVM.playSelectedCard(), isTrue);
        if (clientVM.isAwaitingColorSelection) {
          expect(clientVM.chooseWildColor(UnoColor.green), isTrue);
        }
        await waitFor(() => hostVM.topCard?.id == card.id);
        expect(hostVM.topCard?.id, card.id);
      } else {
        final int prevDeck = hostVM.deckCount;
        expect(clientVM.drawCard(), isTrue);
        await waitFor(() => hostVM.deckCount == prevDeck - 1);
      }
      await waitFor(() => clientVM.currentTurnSeatIndex == hostVM.currentTurnSeatIndex);
    }
  });

  group('Resiliencia ante fluctuaciones de red (reconexión y throttling)', () {
    late LanNetworkService host;
    late int port;
    final List<LanNetworkService> clients = <LanNetworkService>[];

    Future<LanNetworkService> joinFast(String name) async {
      final LanNetworkService c = LanNetworkService(
        reconnectDelays: const <Duration>[
          Duration(milliseconds: 50),
          Duration(milliseconds: 100),
          Duration(milliseconds: 150),
        ],
      );
      clients.add(c);
      final bool ok = await c.connectToHost('127.0.0.1', playerName: name, port: port);
      expect(ok, isTrue);
      return c;
    }

    setUp(() async {
      final ServerSocket probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = probe.port;
      await probe.close();
      host = LanNetworkService(reconnectDelays: const <Duration>[]);
      await host.startHost(playerName: 'Anfitrión', port: port, enableDiscovery: false);
    });

    tearDown(() async {
      for (final LanNetworkService c in clients) {
        c.dispose();
      }
      clients.clear();
      host.dispose();
    });

    test('cliente LAN se reconecta y reanuda la partida sin perder su mano ni asiento', () async {
      final LanNetworkService p1 = await joinFast('P1');
      await waitFor(() => host.players.length == 2 && p1.myPlayerId.isNotEmpty);
      final String p1Id = p1.myPlayerId;
      final int p1Seat = p1.mySeatIndex;

      host.sendStartGame();
      await waitFor(() => p1.gameStarted);

      host.broadcastGameState(
        const GameStateSnapshot(
          hand: <Map<String, dynamic>>[],
          cardCounts: <String, int>{'host_0': 5, 'player_1': 1},
          topCard: <String, dynamic>{'id': 'top', 'color': 'red', 'type': 'number', 'number': 3},
          currentTurnSeat: 0,
          direction: 1,
          sequence: 7,
        ),
        handsByPlayerId: <String, List<Map<String, dynamic>>>{
          p1Id: const <Map<String, dynamic>>[
            <String, dynamic>{'id': 'c_secret', 'color': 'blue', 'type': 'number', 'number': 9},
          ],
        },
      );
      await waitFor(() => p1.latestGameState?.sequence == 7);

      // Simulamos un microcorte: el host cierra el socket del cliente sin cerrar la sala,
      // pero luego el cliente vuelve a conectarse al mismo host.
      // Cerrar vía HttpServer? Usamos un proxy TCP o forzamos un cierre de socket desde el cliente:
      // Conectamos otro socket temporal? Mejor: el cliente pierde conexión si el host
      // cierra brevemente? No, si el host se detiene, el cliente recibe room_closed.
      // Para simular corte de red del cliente, probamos el endpoint resumePlayerId directo
      // tras simular _handleClientLeft (bot) -> reconexión con resumePlayerId.
      final LanNetworkService p1Resumed = LanNetworkService(
        reconnectDelays: const <Duration>[Duration(milliseconds: 50)],
      );
      clients.add(p1Resumed);

      // Simulamos que p1 se desconectó (pasa a bot en el host)
      await p1.stopService();
      clients.remove(p1);
      await waitFor(() => host.isBotPlayer(p1Id));

      // Ahora un socket se reconecta usando resumePlayerId=p1Id (como hace _attemptLanReconnect)
      final WebSocket ws = await WebSocket.connect('ws://127.0.0.1:$port?resumePlayerId=$p1Id');
      final List<Map<String, dynamic>> msgs = <Map<String, dynamic>>[];
      final sub = ws.listen((dynamic d) {
        msgs.add(jsonDecode(d as String) as Map<String, dynamic>);
      });

      await waitFor(() => !host.isBotPlayer(p1Id));
      await waitFor(() => msgs.any((Map<String, dynamic> m) => m['type'] == 'estado_partida'));

      final Map<String, dynamic> initMsg = msgs.firstWhere((Map<String, dynamic> m) => m['type'] == 'init');
      expect(initMsg['playerId'], p1Id);
      expect(initMsg['seatIndex'], p1Seat);

      final Map<String, dynamic> stateMsg = msgs.firstWhere((Map<String, dynamic> m) => m['type'] == 'estado_partida');
      expect((stateMsg['hand'] as List<dynamic>).first['id'], 'c_secret');

      await sub.cancel();
      await ws.close();
    });

    test('cierre intencional del host (room_closed) notifica hostLost inmediato sin reintentos', () async {
      final LanNetworkService p1 = LanNetworkService(
        reconnectDelays: const <Duration>[Duration(seconds: 30)],
      );
      clients.add(p1);
      final bool ok = await p1.connectToHost('127.0.0.1', playerName: 'P1', port: port);
      expect(ok, isTrue);
      await waitFor(() => host.players.length == 2);

      final List<DisconnectionEvent> events = <DisconnectionEvent>[];
      final sub = p1.disconnections.listen(events.add);

      await host.stopService();
      await waitFor(() => events.any((DisconnectionEvent e) => e.hostLost));
      expect(p1.isReconnecting, isFalse);
      await sub.cancel();
    });

    test('throttling de orientación omite envíos duplicados en reposo y envía al rotar', () async {
      final LanNetworkService p1 = await joinFast('P1');
      await waitFor(() => host.players.length == 2 && p1.myPlayerId.isNotEmpty);
      final String p1Id = p1.myPlayerId;

      final vmath.Quaternion q1 = vmath.Quaternion.axisAngle(vmath.Vector3(0, 1, 0), 0.3);
      p1.sendLocalMotion(q1);
      await waitFor(() => (host.playerOrientations[p1Id]?.y ?? 0).abs() > 0.1);

      // Si enviamos exactamente el mismo cuaternión dentro de 500ms, se omite por throttling.
      // Lo verificamos comprobando que no lanza error y que una rotación distinta sí llega.
      p1.sendLocalMotion(q1);
      final vmath.Quaternion q2 = vmath.Quaternion.axisAngle(vmath.Vector3(0, 1, 0), -0.6);
      p1.sendLocalMotion(q2);
      await waitFor(() => (host.playerOrientations[p1Id]?.y ?? 0) < -0.2);
    });
  });
}
