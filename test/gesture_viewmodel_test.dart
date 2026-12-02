import 'dart:async';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/models/card_model.dart';
import 'package:uno_game/services/gesture_service.dart';
import 'package:uno_game/services/sensor_service.dart';
import 'package:uno_game/viewmodels/game_viewmodel.dart';
import 'package:uno_game/viewmodels/gesture_viewmodel.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;

void main() {
  const UnoCard red5 = UnoCard(id: 'r5', color: UnoColor.red, type: UnoType.number, number: 5);
  const UnoCard red7 = UnoCard(id: 'r7', color: UnoColor.red, type: UnoType.number, number: 7);
  const UnoCard green2 = UnoCard(id: 'g2', color: UnoColor.green, type: UnoType.number, number: 2);
  const UnoCard redReverse = UnoCard(id: 'rr', color: UnoColor.red, type: UnoType.reverse);

  final DateTime t0 = DateTime(2026, 1, 1);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  late GameViewModel game;
  late StreamController<SensorSample> accController;
  late StreamController<SensorSample> gyroController;
  late GestureViewModel gestureVm;

  setUp(() {
    game = GameViewModel(random: Random(1));
    accController = StreamController<SensorSample>.broadcast();
    gyroController = StreamController<SensorSample>.broadcast();
    gestureVm = GestureViewModel(
      gameViewModel: game,
      accelerometerSamples: accController.stream,
      gyroscopeSamples: gyroController.stream,
    );
    // Inicializa la estimación de gravedad.
    accController.add(SensorSample(vmath.Vector3(0, 0, 9.81), at(0)));
  });

  tearDown(() async {
    gestureVm.dispose();
    await accController.close();
    await gyroController.close();
  });

  test('unoShake con más de 2 cartas no canta UNO ni muestra feedback', () async {
    game.debugSetState(hand: <UnoCard>[red7, green2, red5], top: red5);
    final String initialStatus = game.statusMessage;

    accController.add(SensorSample(vmath.Vector3(0, 0, 9.81 + 12), at(20)));
    await Future<void>.delayed(Duration.zero);

    expect(game.unoCalled, isFalse);
    expect(game.statusMessage, initialStatus);
    expect(gestureVm.lastGesture, isNull);
    expect(gestureVm.gestureCount, 0);
  });

  test('unoShake con 2 cartas canta UNO y actualiza feedback', () async {
    game.debugSetState(hand: <UnoCard>[red7, green2], top: red5);

    accController.add(SensorSample(vmath.Vector3(0, 0, 9.81 + 12), at(20)));
    await Future<void>.delayed(Duration.zero);

    expect(game.unoCalled, isTrue);
    expect(gestureVm.lastGesture, GestureType.unoShake);
    expect(gestureVm.gestureCount, 1);
  });

  test('throwCard con carta inválida no actualiza feedback', () async {
    game.debugSetState(hand: <UnoCard>[green2, red7], top: red5);
    game.selectCard(green2);

    gyroController.add(SensorSample(vmath.Vector3(-5.0, 0, 0), at(20)));
    await Future<void>.delayed(Duration.zero);

    expect(game.hand.length, 2);
    expect(gestureVm.lastGesture, isNull);
    expect(gestureVm.gestureCount, 0);
  });

  test('throwCard con carta válida juega la carta y actualiza feedback', () async {
    game.debugSetState(hand: <UnoCard>[red7, green2], top: red5);
    game.selectCard(red7);

    gyroController.add(SensorSample(vmath.Vector3(-5.0, 0, 0), at(20)));
    await Future<void>.delayed(Duration.zero);

    expect(game.topCard, red7);
    expect(game.hand, <UnoCard>[green2]);
    expect(gestureVm.lastGesture, GestureType.throwCard);
    expect(gestureVm.gestureCount, 1);
  });

  test('reverseTwist confirma Reversa solo cuando el juego la espera', () async {
    game.debugSetState(hand: <UnoCard>[redReverse, green2, red7], top: red5);
    game.selectCard(redReverse);
    expect(game.playSelectedCard(), isTrue);
    expect(game.isAwaitingReverseConfirmation, isTrue);

    for (int ms = 20; ms <= 620; ms += 20) {
      gyroController.add(SensorSample(vmath.Vector3(0, 0, 4.0), at(ms)));
    }
    await Future<void>.delayed(Duration.zero);

    expect(game.isAwaitingReverseConfirmation, isFalse);
    expect(game.isClockwise, isFalse);
    expect(gestureVm.lastGesture, GestureType.reverseTwist);
    expect(gestureVm.gestureCount, 1);
  });

  test('toggleGestures desactiva los gestos y los umbrales son configurables', () async {
    gestureVm.throwThreshold = 6.0;
    gestureVm.unoShakeThreshold = 10.0;
    gestureVm.twistAngleThreshold = 2.0;
    expect(gestureVm.throwThreshold, 6.0);
    expect(gestureVm.unoShakeThreshold, 10.0);
    expect(gestureVm.twistAngleThreshold, 2.0);

    gestureVm.toggleGestures();
    expect(gestureVm.gesturesEnabled, isFalse);

    game.debugSetState(hand: <UnoCard>[red7, green2], top: red5);
    game.selectCard(red7);
    gyroController.add(SensorSample(vmath.Vector3(-8.0, 0, 0), at(20)));
    await Future<void>.delayed(Duration.zero);

    expect(game.hand.length, 2);
    expect(gestureVm.gestureCount, 0);
  });
}
