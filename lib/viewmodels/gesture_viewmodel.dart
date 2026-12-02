import 'dart:async';
import 'package:flutter/foundation.dart';
import '../services/gesture_service.dart';
import '../services/sensor_service.dart';
import 'acciones_juego_local.dart';
import 'sensor_viewmodel.dart';

/// ViewModel que traduce los gestos detectados (RF-20 a RF-22) en acciones del juego.
///
/// Cada gesto llama al mismo método de [AccionesJuegoLocal] que su botón táctil
/// equivalente, así ambas vías aplican exactamente las mismas reglas. Funciona
/// con cualquier mesa cuyo ViewModel implemente [AccionesJuegoLocal].
class GestureViewModel extends ChangeNotifier {
  GestureViewModel({
    required this.gameViewModel,
    SensorViewModel? sensorViewModel,
    Stream<SensorSample>? accelerometerSamples,
    Stream<SensorSample>? gyroscopeSamples,
  }) : assert(
          sensorViewModel != null || (accelerometerSamples != null && gyroscopeSamples != null),
          'Provide sensorViewModel or both sample streams',
        ) {
    _service = GestureService(onGesture: _onGesture);
    final Stream<SensorSample> accStream = accelerometerSamples ?? sensorViewModel!.accelerometerSamples;
    final Stream<SensorSample> gyroStream = gyroscopeSamples ?? sensorViewModel!.gyroscopeSamples;
    _accSubscription = accStream.listen(
      (SensorSample s) => _service.addAccelerometer(s.value, s.timestamp),
    );
    _gyroSubscription = gyroStream.listen(
      (SensorSample s) => _service.addGyroscope(s.value, s.timestamp),
    );
    gameViewModel.addListener(_syncWithGame);
    _syncWithGame();
  }

  final AccionesJuegoLocal gameViewModel;
  late final GestureService _service;
  StreamSubscription<SensorSample>? _accSubscription;
  StreamSubscription<SensorSample>? _gyroSubscription;

  bool _gesturesEnabled = true;
  GestureType? _lastGesture;
  int _gestureCount = 0;

  bool get gesturesEnabled => _gesturesEnabled;

  /// Último gesto reconocido (para dar feedback visual en el HUD).
  GestureType? get lastGesture => _lastGesture;

  /// Aumenta con cada gesto reconocido (para animar el feedback).
  int get gestureCount => _gestureCount;

  /// RF-20: umbral configurable del gesto de lanzar (rad/s).
  double get throwThreshold => _service.throwThreshold;
  set throwThreshold(double value) {
    _service.throwThreshold = value;
    notifyListeners();
  }

  /// RF-22 / RF-08: umbral configurable de la sacudida para cantar UNO (m/s²).
  double get unoShakeThreshold => _service.unoShakeThreshold;
  set unoShakeThreshold(double value) {
    _service.unoShakeThreshold = value;
    notifyListeners();
  }

  /// RF-21 / RF-08: ángulo configurable para confirmar la Reversa (rad).
  double get twistAngleThreshold => _service.twistAngleThreshold;
  set twistAngleThreshold(double value) {
    _service.twistAngleThreshold = value;
    notifyListeners();
  }

  void toggleGestures() {
    _gesturesEnabled = !_gesturesEnabled;
    notifyListeners();
  }

  /// El giro de Reversa solo se escucha mientras el juego lo espera.
  void _syncWithGame() {
    _service.reverseTwistEnabled = gameViewModel.isAwaitingReverseConfirmation;
  }

  void _onGesture(GestureType gesture) {
    if (!_gesturesEnabled) return;

    switch (gesture) {
      case GestureType.throwCard:
        // RF-20: solo con una carta seleccionada y jugada válida.
        if (gameViewModel.selectedCard == null || !gameViewModel.playSelectedCard()) return;
      case GestureType.reverseTwist:
        if (!gameViewModel.isAwaitingReverseConfirmation || !gameViewModel.confirmReverse()) return;
      case GestureType.unoShake:
        // RF-22 / RNF-08: no disparar ni mostrar feedback si no corresponde cantar UNO.
        if (!gameViewModel.canCallUno || !gameViewModel.callUno()) return;
    }

    _lastGesture = gesture;
    _gestureCount++;
    notifyListeners();
  }

  @override
  void dispose() {
    _accSubscription?.cancel();
    _gyroSubscription?.cancel();
    gameViewModel.removeListener(_syncWithGame);
    super.dispose();
  }
}
