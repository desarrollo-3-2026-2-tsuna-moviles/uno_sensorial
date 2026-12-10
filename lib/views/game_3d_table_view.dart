import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../models/card_model.dart';
import '../models/player_model.dart';
import '../viewmodels/game_3d_viewmodel.dart';
import '../viewmodels/gesture_viewmodel.dart';
import '../viewmodels/lobby_viewmodel.dart';
import '../viewmodels/sensor_viewmodel.dart';
import '../viewmodels/settings_viewmodel.dart';
import 'vr/pseudo_view.dart';
import 'widgets/animacion_confirmacion.dart';
import 'widgets/end_game_dialog.dart';
import 'widgets/game_hud_overlay.dart';
import 'widgets/hud_sensores_overlay.dart';
import 'widgets/vr_table_scene.dart';

/// Vista unificada del escenario 3D (Solo / Multijugador LAN) en primera persona.
/// El jugador está sentado a la mesa con su mano delante y los rivales a su alrededor.
///
/// Dos modos según si la mano está seleccionada:
/// 1. Modo Vista (mano NO seleccionada): el sensor gira la cabeza (yaw/pitch).
/// 2. Modo Mano (mano SELECCIONADA): la vista se congela y el sensor gira la mano
///    libremente (a futuro, para mostrar las cartas).
///
/// También se puede controlar arrastrando el mouse para pruebas en PC.
class Game3DTableView extends StatefulWidget {
  final Game3DViewModel game3DViewModel;
  final SensorViewModel sensorViewModel;
  final VoidCallback onExit;

  /// Solo en multijugador: fuente de las orientaciones de los rivales (RF-19).
  final LobbyViewModel? lobbyViewModel;

  /// RF-08: sensibilidad guardada en Configuración (opcional).
  final SettingsViewModel? ajustes;

  const Game3DTableView({
    super.key,
    required this.game3DViewModel,
    required this.sensorViewModel,
    required this.onExit,
    this.lobbyViewModel,
    this.ajustes,
  });

  @override
  State<Game3DTableView> createState() => _Game3DTableViewState();
}

class _Game3DTableViewState extends State<Game3DTableView> with SingleTickerProviderStateMixin {
  late final AnimationController _rotationAnimationController;

  /// Gestos (RF-20 a RF-22) conectados a las acciones de esta mesa.
  late final GestureViewModel _gestureViewModel;
  bool _isHandSelected = false;

  // Acumuladores del mouse (grados). En modo Vista: dx -> yaw, dy -> pitch.
  // En modo Mano: dx -> roll, dy -> pitch.
  double _mousePitchDeg = 0.0;
  double _mouseRollDeg = 0.0;
  double _mouseYawDeg = 0.0;

  // Continuidad al cambiar de modo
  double _yawOffset = 0.0;
  double _pitchOffset = 0.0;
  double _frozenYaw = 0.0;
  double _frozenPitch = 0.0;
  vmath.Quaternion _handReference = vmath.Quaternion.identity();
  bool _mostrandoManoARivales = false;
  String _ultimaFirmaManoRevelada = '';
  bool _endGameDialogShown = false;

  @override
  void initState() {
    super.initState();
    // Forzar orientación horizontal durante la partida
    SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.sensorViewModel.updateOrientation(Orientation.landscape);
    });

    _rotationAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();

    _gestureViewModel = GestureViewModel(
      gameViewModel: widget.game3DViewModel,
      sensorViewModel: widget.sensorViewModel,
    );
    widget.ajustes?.aplicarAGestos(_gestureViewModel); // RF-08

    widget.sensorViewModel.addListener(_sincronizarManoRevelada);
    widget.game3DViewModel.addListener(_sincronizarManoRevelada);
    widget.game3DViewModel.addListener(_checkEndGame);
  }

  @override
  void dispose() {
    widget.sensorViewModel.removeListener(_sincronizarManoRevelada);
    widget.game3DViewModel.removeListener(_sincronizarManoRevelada);
    widget.game3DViewModel.removeListener(_checkEndGame);
    if (_mostrandoManoARivales) {
      widget.lobbyViewModel?.sendHandReveal(const <UnoCard>[]);
    }
    _gestureViewModel.dispose();
    _rotationAnimationController.dispose();
    // Restablecer orientaciones adaptativas al salir
    SystemChrome.setPreferredOrientations(<DeviceOrientation>[
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  vmath.Quaternion _conjugate(vmath.Quaternion q) => vmath.Quaternion(-q.x, -q.y, -q.z, q.w);

  /// Dirección de la mirada: sensor + desfase acumulado, o la congelada en Modo Mano.
  ({double yaw, double pitch}) _currentLook() {
    if (_isHandSelected) return (yaw: _frozenYaw, pitch: _frozenPitch);
    final SensorViewModel sensor = widget.sensorViewModel;
    return (
      yaw: PseudoView.clampYaw(sensor.yaw + _yawOffset),
      pitch: PseudoView.clampPitch(sensor.pitch + _pitchOffset),
    );
  }

  void _toggleHandSelection() {
    setState(() {
      final SensorViewModel sensor = widget.sensorViewModel;
      if (!_isHandSelected) {
        final look = _currentLook();
        _frozenYaw = look.yaw;
        _frozenPitch = look.pitch;
        _handReference = _conjugate(sensor.rotationQuaternion);
        _isHandSelected = true;
      } else {
        _yawOffset = _frozenYaw - sensor.yaw;
        _pitchOffset = _frozenPitch - sensor.pitch;
        _isHandSelected = false;
      }
    });
  }

  void _onMousePanUpdate(DragUpdateDetails details) {
    setState(() {
      _mousePitchDeg += details.delta.dy * 0.35;
      if (_isHandSelected) {
        _mouseRollDeg += details.delta.dx * 0.35;
      } else {
        _mouseYawDeg = (_mouseYawDeg + details.delta.dx * 0.35).clamp(-100.0, 100.0);
        _mousePitchDeg = _mousePitchDeg.clamp(-80.0, 80.0);
      }
      widget.sensorViewModel.updateSimulationAngles(_mousePitchDeg, _mouseRollDeg, _mouseYawDeg);
    });
  }

  /// RF-23: toma la orientación actual como punto cero al instante, sin pausar.
  /// También re-centra la vista y la mano para que todo quede recto.
  void _calibrar() {
    final bool isMobile =
        !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
    if (isMobile && widget.sensorViewModel.isSimulationMode) {
      widget.sensorViewModel.setSimulationMode(false);
    }
    widget.sensorViewModel.calibrateCurrentPosition();
    setState(() {
      if (!isMobile && widget.sensorViewModel.isSimulationMode) {
        _mousePitchDeg = 0.0;
        _mouseRollDeg = 0.0;
        _mouseYawDeg = 0.0;
        widget.sensorViewModel.updateSimulationAngles(0.0, 0.0, 0.0);
      }
      _yawOffset = 0.0;
      _pitchOffset = 0.0;
      _frozenYaw = 0.0;
      _frozenPitch = 0.0;
      _handReference = _conjugate(widget.sensorViewModel.rotationQuaternion);
    });
  }

  /// Juega la carta tocada dos veces (o la seleccionada).
  void _jugarCarta(UnoCard card) {
    final Game3DViewModel vm = widget.game3DViewModel;
    if (vm.selectedCard?.id != card.id) vm.selectCard(card);
    vm.playSelectedCard();
  }

  void _checkEndGame() {
    final Game3DViewModel vm = widget.game3DViewModel;
    if (!vm.isGameOver) {
      _endGameDialogShown = false;
      return;
    }
    final PlayerModel? winner = vm.winner;
    if (winner == null || _endGameDialogShown) return;
    _endGameDialogShown = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (BuildContext dialogContext) => EndGameDialog(
          winner: winner,
          players: vm.players,
          localPlayerId: vm.localPlayerId,
          onPlayAgain: () {
            Navigator.of(dialogContext).pop();
            _endGameDialogShown = false;
            if (vm.isMultiplayer) {
              widget.onExit();
            } else {
              vm.setupSoloGame(botCount: vm.botCount, difficulty: vm.difficulty);
            }
          },
          onExit: () {
            Navigator.of(dialogContext).pop();
            widget.onExit();
          },
        ),
      );
    });
  }

  vmath.Quaternion _currentHandRotation() => _isHandSelected
      ? _handReference * widget.sensorViewModel.rotationQuaternion
      : widget.sensorViewModel.rotationQuaternion;

  void _sincronizarManoRevelada() {
    final LobbyViewModel? lobby = widget.lobbyViewModel;
    if (lobby == null) return;

    final bool mostrando = _currentHandRotation().rotated(vmath.Vector3(0, 0, 1)).z < 0;
    final List<UnoCard> mano = widget.game3DViewModel.localHand;
    final String firma = mostrando ? mano.map((UnoCard c) => c.id).join(',') : '';

    if (mostrando == _mostrandoManoARivales && firma == _ultimaFirmaManoRevelada) return;

    _mostrandoManoARivales = mostrando;
    _ultimaFirmaManoRevelada = firma;
    lobby.sendHandReveal(mostrando ? mano : const <UnoCard>[]);
  }

  /// RF-19: orientación de cada rival según su teléfono (vacío en modo solo).
  Map<String, vmath.Quaternion> _orientacionesRivales(List<PlayerModel> mesa) {
    final LobbyViewModel? lobby = widget.lobbyViewModel;
    if (lobby == null) return const <String, vmath.Quaternion>{};
    return orientacionesDeRivales(
      mesa: mesa,
      jugadoresRed: lobby.players,
      miId: lobby.myPlayerId,
      orientaciones: lobby.playerOrientations,
    );
  }

  /// Cartas reveladas de cada rival cuando voltea su teléfono hacia la mesa.
  Map<String, List<UnoCard>> _manosReveladasRivales(List<PlayerModel> mesa) {
    final LobbyViewModel? lobby = widget.lobbyViewModel;
    if (lobby == null) return const <String, List<UnoCard>>{};
    return manosReveladasDeRivales(
      mesa: mesa,
      jugadoresRed: lobby.players,
      miId: lobby.myPlayerId,
      manosReveladas: lobby.revealedHands,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        supportedDevices: const <PointerDeviceKind>{PointerDeviceKind.mouse, PointerDeviceKind.trackpad},
        onPanUpdate: _onMousePanUpdate,
        onDoubleTap: _calibrar,
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            widget.game3DViewModel,
            widget.sensorViewModel,
            if (widget.lobbyViewModel != null) widget.lobbyViewModel!,
          ]),
          builder: (BuildContext context, Widget? child) {
            final List<PlayerModel> players = widget.game3DViewModel.players;
            final LobbyViewModel? lobby = widget.lobbyViewModel;
            final List<PlayerModel> baseSeated = players.isNotEmpty
                ? players
                : <PlayerModel>[PlayerModel(id: 'me', name: 'Tú', seatIndex: 0)];
            final List<PlayerModel> seated = lobby == null
                ? baseSeated
                : baseSeated.map((PlayerModel p) {
                    final bool isBot = lobby.isBotPlayer(p.id);
                    if (isBot == p.isBot) return p;
                    return PlayerModel(
                      id: p.id,
                      name: p.name,
                      seatIndex: p.seatIndex,
                      cards: p.cards,
                      isReady: p.isReady,
                      rotation: p.rotation,
                      isBot: isBot,
                    );
                  }).toList();

            final look = _currentLook();
            final vmath.Quaternion handQ = _currentHandRotation();

            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                VrTableScene(
                  players: seated,
                  currentTurnSeatIndex: widget.game3DViewModel.currentTurnSeatIndex,
                  topCard: widget.game3DViewModel.topCard,
                  rotationController: _rotationAnimationController,
                  yaw: look.yaw,
                  pitch: look.pitch,
                  handRotation: handQ,
                  isHandSelected: _isHandSelected,
                  onPlayCard: _jugarCarta,
                  onDrawCard: widget.game3DViewModel.drawCard,
                  selectedCardId: widget.game3DViewModel.selectedCard?.id,
                  onSelectCard: widget.game3DViewModel.selectCard,
                  isClockwise: widget.game3DViewModel.isClockwise,
                  remoteOrientations: _orientacionesRivales(seated),
                  remoteRevealedHands: _manosReveladasRivales(seated),
                ),

                // Selector de modo: mover la vista o mover la mano
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: _ModeToggle(isHandSelected: _isHandSelected, onTap: _toggleHandSelection),
                ),

                GameHudOverlay(
                  game3DViewModel: widget.game3DViewModel,
                  onExit: widget.onExit,
                ),

                // RF-21 / RF-22: animación al confirmar Reversa o cantar ¡UNO!
                AnimacionConfirmacion(
                  unoCount: widget.game3DViewModel.unoCount,
                  reverseCount: widget.game3DViewModel.reverseCount,
                  isClockwise: widget.game3DViewModel.isClockwise,
                ),

                if (widget.lobbyViewModel?.isReconnecting ?? false)
                  const Positioned(
                    top: 10,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _ReconnectingBanner(),
                    ),
                  ),

                // RF-23 / RF-24 / RNF-06: calibración rápida y controles táctiles.
                HudSensoresOverlay(
                  onCalibrar: _calibrar,
                  onLanzarCarta: () => widget.game3DViewModel.playSelectedCard(),
                  onUno: () => widget.game3DViewModel.callUno(),
                  onRobar: () => widget.game3DViewModel.drawCard(),
                  puedeLanzar: widget.game3DViewModel.selectedCard != null &&
                      widget.game3DViewModel.isLocalPlayerTurn &&
                      !widget.game3DViewModel.isAwaitingReverseConfirmation &&
                      !widget.game3DViewModel.isAwaitingColorSelection &&
                      !widget.game3DViewModel.isGameOver,
                  puedeCantarUno: widget.game3DViewModel.canCallUno,
                  puedeRobar: widget.game3DViewModel.isLocalPlayerTurn &&
                      !widget.game3DViewModel.isAwaitingReverseConfirmation &&
                      !widget.game3DViewModel.isAwaitingColorSelection &&
                      !widget.game3DViewModel.isGameOver,
                  esperandoReversa: widget.game3DViewModel.isAwaitingReverseConfirmation,
                  onConfirmarReversa: () => widget.game3DViewModel.confirmReverse(),
                ),

                // RF-11: selector de color al jugar un Comodín o Comodín +4
                if (widget.game3DViewModel.isAwaitingColorSelection)
                  _WildColorPickerOverlay(
                    onSelectColor: (UnoColor color) => widget.game3DViewModel.chooseWildColor(color),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  final bool isHandSelected;
  final VoidCallback onTap;

  const _ModeToggle({required this.isHandSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final Color fg = isHandSelected ? Colors.black : Colors.amberAccent;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isHandSelected ? const Color(0xFFFFD700) : Colors.black87,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: isHandSelected ? Colors.white : Colors.amberAccent, width: isHandSelected ? 2 : 1.2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(isHandSelected ? Icons.pan_tool : Icons.remove_red_eye, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                isHandSelected ? 'MODO MANO (el sensor gira las cartas)' : 'MODO VISTA (el sensor gira la cabeza)',
                style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// RF-11: selector de color para Comodín y Comodín +4 (botones >= 48x48 dp).
class _WildColorPickerOverlay extends StatelessWidget {
  final void Function(UnoColor color) onSelectColor;

  const _WildColorPickerOverlay({required this.onSelectColor});

  @override
  Widget build(BuildContext context) {
    const List<({UnoColor color, String label, Color bg, Color fg})> options =
        <({UnoColor color, String label, Color bg, Color fg})>[
      (color: UnoColor.red, label: 'Rojo', bg: Color(0xFFD32F2F), fg: Colors.white),
      (color: UnoColor.blue, label: 'Azul', bg: Color(0xFF0055B8), fg: Colors.white),
      (color: UnoColor.green, label: 'Verde', bg: Color(0xFF2E7D32), fg: Colors.white),
      (color: UnoColor.yellow, label: 'Amarillo', bg: Color(0xFFFBC02D), fg: Colors.black),
    ];

    return Container(
      color: Colors.black54,
      alignment: Alignment.center,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF16163A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.amberAccent, width: 2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text(
              'Elige el nuevo color',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: <Widget>[
                for (final opt in options)
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 120, minHeight: 48),
                    child: ElevatedButton(
                      onPressed: () => onSelectColor(opt.color),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: opt.bg,
                        foregroundColor: opt.fg,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(opt.label, style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReconnectingBanner extends StatelessWidget {
  const _ReconnectingBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xCC16163A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFF9F1C)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFFFFD60A),
            ),
          ),
          SizedBox(width: 8),
          Text(
            'Reconectando...',
            style: TextStyle(
              color: Color(0xFFFFD60A),
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
