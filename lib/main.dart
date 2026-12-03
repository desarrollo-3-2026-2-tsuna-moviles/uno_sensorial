import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'engine/uno_rules_engine.dart';
import 'services/lan_network_service.dart';
import 'services/stats_service.dart';
import 'viewmodels/game_3d_viewmodel.dart';
import 'viewmodels/lobby_viewmodel.dart';
import 'viewmodels/sensor_viewmodel.dart';
import 'views/game_3d_table_view.dart';
import 'views/login_view.dart';
import 'views/menu_view.dart';
import 'views/multiplayer_view.dart';
import 'views/settings_view.dart';
import 'views/waiting_room_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  runApp(const UnoGameApp());
}

/// Aplicación Principal con navegación hacia el Escenario 3D desde el Modo Solo
class UnoGameApp extends StatelessWidget {
  const UnoGameApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UNO Juego 3D',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D0D1A),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE63946),
          brightness: Brightness.dark,
        ),
      ),
      home: const _NavigationFlowHandler(),
    );
  }
}

class _NavigationFlowHandler extends StatefulWidget {
  const _NavigationFlowHandler();

  @override
  State<_NavigationFlowHandler> createState() => _NavigationFlowHandlerState();
}

class _NavigationFlowHandlerState extends State<_NavigationFlowHandler> {
  AppUser? _currentUser;
  String _currentScreen = 'login';
  String _activeRoomCode = 'ABCD12';
  bool _isRoomHost = true;

  late final SensorViewModel _sensorViewModel;
  late final StatsService _statsService;

  // RF-25 a RF-30: red local (un solo servicio para toda la app)
  late final LanNetworkService _netService;
  late final LobbyViewModel _lobbyViewModel;

  // RF-31: alertas de desconexión
  StreamSubscription<DisconnectionEvent>? _disconnectionSub;
  Game3DViewModel? _multiplayerGameVM; // partida LAN abierta (null si no hay)

  @override
  void initState() {
    super.initState();
    _sensorViewModel = SensorViewModel();
    _statsService = StatsService();
    _netService = LanNetworkService();
    _lobbyViewModel = LobbyViewModel(netService: _netService);
    _disconnectionSub = _lobbyViewModel.disconnections.listen(_onDisconnection);
  }

  /// RF-31: muestra la alerta visual de desconexión.
  void _onDisconnection(DisconnectionEvent event) {
    if (!mounted) return;

    if (!event.hostLost) {
      _mostrarAlertaDesconexion(event);
      return;
    }

    // Sin anfitrión no hay partida: se vuelve a la pantalla multijugador.
    _lobbyViewModel.stopMotionSync();
    if (_multiplayerGameVM != null) {
      // whenComplete() de push() libera _multiplayerGameVM y llama dispose() tras cerrar la ruta.
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    }
    _lobbyViewModel.disconnect();
    _navigateTo('multiplayer');
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        icon: const Icon(Icons.wifi_off, color: Color(0xFFE63946), size: 36),
        title: const Text('Conexión perdida'),
        content: const Text('Se perdió la conexión con el anfitrión de la sala. La partida terminó.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
  }

  void _mostrarAlertaDesconexion(DisconnectionEvent event) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF2A1A1A),
        duration: const Duration(seconds: 4),
        content: Row(
          children: <Widget>[
            Icon(
              event.replacedByBot ? Icons.smart_toy : Icons.person_off,
              color: const Color(0xFFFFD60A),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(event.message, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _disconnectionSub?.cancel();
    _sensorViewModel.dispose();
    _statsService.dispose();
    _lobbyViewModel.dispose();
    _netService.dispose();
    super.dispose();
  }

  void _mostrarMensaje(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  /// RF-25: Crear sala. El código de la sala es la IP de este celular.
  Future<void> _crearSala() async {
    final bool ok = await _lobbyViewModel.startHost(_currentUser!.name);
    if (!mounted) return;
    if (!ok) {
      _mostrarMensaje('No se pudo crear la sala. Revisa que estés en Wi-Fi.');
      return;
    }
    final String ip = await _netService.fetchLocalIp();
    setState(() {
      _activeRoomCode = ip;
      _isRoomHost = true;
      _currentScreen = 'waiting';
    });
  }

  /// RF-27: Unirse a una sala con la IP del anfitrión.
  Future<void> _unirseASala(String ip) async {
    final bool ok = await _lobbyViewModel.connectToHost(ip, _currentUser!.name);
    if (!mounted) return;
    if (!ok) {
      _mostrarMensaje('No se pudo conectar a $ip');
      return;
    }
    setState(() {
      _activeRoomCode = ip;
      _isRoomHost = false;
      _currentScreen = 'waiting';
    });
  }

  /// Crear sala en el servidor relay online (uno.tsuna2001.win).
  Future<void> _crearSalaOnline() async {
    final String? code = await _lobbyViewModel.startOnlineHost(_currentUser!.name);
    if (!mounted) return;
    if (code == null) {
      _mostrarMensaje('No se pudo conectar al servidor online.');
      return;
    }
    setState(() {
      _activeRoomCode = code;
      _isRoomHost = true;
      _currentScreen = 'waiting';
    });
  }

  /// Unirse a una sala en el servidor relay online usando su código.
  Future<void> _unirseASalaOnline(String code) async {
    final String normalized = code.trim().toUpperCase();
    final bool ok = await _lobbyViewModel.connectToOnlineRoom(normalized, _currentUser!.name);
    if (!mounted) return;
    if (!ok) {
      _mostrarMensaje('No se pudo unir a la sala $normalized');
      return;
    }
    setState(() {
      _activeRoomCode = normalized;
      _isRoomHost = false;
      _currentScreen = 'waiting';
    });
  }

  /// Inicia la partida en red y empieza a sincronizar los sensores a 20 Hz (RF-29/RF-30).
  void _startMultiplayerGame() {
    if (_isRoomHost) {
      _lobbyViewModel.startGame(); // avisa a todos los clientes
    }

    final Game3DViewModel game3DVM = Game3DViewModel(
      onGameFinished: (GameResultRecord result) {
        final AppUser? user = _currentUser;
        if (user != null) {
          _statsService.recordGameResult(userId: user.name, result: result);
        }
      },
    );
    if (_lobbyViewModel.players.isEmpty) {
      game3DVM.setupSoloGame(botCount: 1, difficulty: 'Normal');
    } else {
      game3DVM.setupMultiplayerGame(
        _lobbyViewModel.players,
        localPlayerId: _lobbyViewModel.myPlayerId,
        lobbyViewModel: _lobbyViewModel,
      );
    }

    _lobbyViewModel.startMotionSync(() => _sensorViewModel.rotationQuaternion);

    _multiplayerGameVM = game3DVM;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Game3DTableView(
          game3DViewModel: game3DVM,
          sensorViewModel: _sensorViewModel,
          // RF-19: las manos rivales reflejan la orientación de cada teléfono.
          lobbyViewModel: _lobbyViewModel,
          onExit: () {
            Navigator.of(context).pop();
          },
        ),
      ),
    ).whenComplete(() {
      if (identical(_multiplayerGameVM, game3DVM)) {
        _multiplayerGameVM = null;
      }
      _lobbyViewModel.stopMotionSync();
      game3DVM.dispose();
      if (_lobbyViewModel.isConnected) {
        _lobbyViewModel.disconnect();
        if (mounted && _currentScreen == 'waiting') {
          _navigateTo('multiplayer');
        }
      }
    });
  }

  Future<void> _salirDeSala() async {
    await _lobbyViewModel.disconnect();
    _navigateTo('multiplayer');
  }

  void _onLogin(AppUser user) {
    setState(() {
      _currentUser = user;
      _currentScreen = 'menu';
    });
  }

  void _onLogout() {
    setState(() {
      _currentUser = null;
      _currentScreen = 'login';
    });
  }

  void _navigateTo(String screen) {
    setState(() => _currentScreen = screen);
  }

  void _startSolo3DGame(int botCount, [String difficulty = 'Normal']) {
    final Game3DViewModel game3DVM = Game3DViewModel(
      onGameFinished: (GameResultRecord result) {
        final AppUser? user = _currentUser;
        if (user != null) {
          _statsService.recordGameResult(userId: user.name, result: result);
        }
      },
    );
    game3DVM.setupSoloGame(
      botCount: botCount,
      difficulty: difficulty,
      localPlayerName: _currentUser?.name ?? 'Tú',
    );

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Game3DTableView(
          game3DViewModel: game3DVM,
          sensorViewModel: _sensorViewModel,
          onExit: () {
            Navigator.of(context).pop();
            game3DVM.dispose();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_currentUser == null || _currentScreen == 'login') {
      return LoginView(onLogin: _onLogin);
    }

    switch (_currentScreen) {
      case 'menu':
        return MenuPrincipalView(
          user: _currentUser!,
          onStartSoloGame: (int botCount, String difficulty) => _startSolo3DGame(botCount, difficulty),
          onMultiplayer: () => _navigateTo('multiplayer'),
          onSettings: () => _navigateTo('settings'),
          onStats: () => _navigateTo('stats'),
        );

      case 'multiplayer':
        return MultiplayerView(
          lobbyViewModel: _lobbyViewModel,
          onCreateRoom: (String code) => _crearSala(),
          onJoinRoom: (String ip) => _unirseASala(ip),
          onCreateOnlineRoom: _crearSalaOnline,
          onJoinOnlineRoom: _unirseASalaOnline,
          onBack: () => _navigateTo('menu'),
        );

      case 'waiting':
        return WaitingRoomView(
          user: _currentUser!,
          roomCode: _activeRoomCode,
          isHost: _isRoomHost,
          lobbyViewModel: _lobbyViewModel,
          onStartGame: _startMultiplayerGame,
          onBack: _salirDeSala,
        );

      case 'settings':
        return SettingsView(
          user: _currentUser!,
          onBack: () => _navigateTo('menu'),
          onLogout: _onLogout,
        );

      case 'stats':
        return _StatsView(
          userName: _currentUser!.name,
          statsService: _statsService,
          onBack: () => _navigateTo('menu'),
        );

      default:
        return MenuPrincipalView(
          user: _currentUser!,
          onStartSoloGame: (int botCount, String difficulty) => _startSolo3DGame(botCount, difficulty),
          onMultiplayer: () => _navigateTo('multiplayer'),
          onSettings: () => _navigateTo('settings'),
          onStats: () => _navigateTo('stats'),
        );
    }
  }
}

class _StatsView extends StatelessWidget {
  final String userName;
  final StatsService statsService;
  final VoidCallback onBack;

  const _StatsView({
    required this.userName,
    required this.statsService,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: statsService,
      builder: (BuildContext context, _) {
        final PlayerStats stats = statsService.getStats(userName);
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new),
              onPressed: onBack,
            ),
            title: Text('Estadísticas · $userName'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: <Widget>[
              _StatTile(label: 'Partidas jugadas', value: '${stats.gamesPlayed}'),
              _StatTile(label: 'Victorias', value: '${stats.wins}'),
              _StatTile(label: 'Derrotas', value: '${stats.losses}'),
              _StatTile(label: 'Racha actual', value: '${stats.currentStreak}'),
              _StatTile(label: 'Mejor racha', value: '${stats.bestStreak}'),
            ],
          ),
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;

  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF16163A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: const TextStyle(color: Color(0xFFF0F0F0), fontWeight: FontWeight.bold, fontSize: 15)),
          Text(value, style: const TextStyle(color: Color(0xFFFFD60A), fontWeight: FontWeight.w900, fontSize: 18)),
        ],
      ),
    );
  }
}
