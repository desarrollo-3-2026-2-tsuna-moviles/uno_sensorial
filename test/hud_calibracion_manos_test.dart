import 'dart:async';
import 'dart:math';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uno_game/models/card_model.dart';
import 'package:uno_game/models/player_model.dart';
import 'package:uno_game/services/sensor_service.dart';
import 'package:uno_game/viewmodels/game_3d_viewmodel.dart';
import 'package:uno_game/viewmodels/gesture_viewmodel.dart';
import 'package:uno_game/viewmodels/lobby_viewmodel.dart';
import 'package:uno_game/viewmodels/sensor_viewmodel.dart';
import 'package:uno_game/views/game_3d_table_view.dart';
import 'package:uno_game/views/widgets/animacion_confirmacion.dart';
import 'package:uno_game/views/widgets/carta_uno_widget.dart';
import 'package:uno_game/views/widgets/hud_sensores_overlay.dart';
import 'package:uno_game/views/widgets/mano_local_widget.dart';
import 'package:uno_game/views/widgets/mano_remota_widget.dart';
import 'package:uno_game/views/widgets/mano_transformada.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;

UnoCard _carta(Game3DViewModel vm, String id) => vm.localHand.firstWhere((UnoCard c) => c.id == id);

void main() {
  group('Game3DViewModel: acciones del jugador local (RF-20 a RF-24)', () {
    late Game3DViewModel vm;

    setUp(() {
      vm = Game3DViewModel()..setupSoloGame(botCount: 2, difficulty: 'Normal');
    });

    tearDown(() => vm.dispose());

    test('lanzar sin carta seleccionada no hace nada', () {
      expect(vm.playSelectedCard(), isFalse);
      expect(vm.localHand.length, 4);
    });

    test('aplica la validación de RF-10', () {
      // La carta superior inicial es un 7 rojo.
      vm.selectCard(_carta(vm, 'c2')); // +2 amarillo: no coincide
      expect(vm.playSelectedCard(), isFalse);

      vm.selectCard(_carta(vm, 'c1')); // 7 rojo: coincide
      expect(vm.playSelectedCard(), isTrue);
      expect(vm.topCard!.id, 'c1');
      expect(vm.selectedCard, isNull);
    });

    test('la Reversa espera confirmación y cambia el sentido (RF-21)', () {
      vm.selectCard(_carta(vm, 'c4'));
      expect(vm.playSelectedCard(), isTrue);
      expect(vm.isAwaitingReverseConfirmation, isTrue);

      expect(vm.confirmReverse(), isTrue);
      expect(vm.isClockwise, isFalse);
      expect(vm.reverseCount, 1);
      expect(vm.isAwaitingReverseConfirmation, isFalse);
    });

    test('cantar UNO solo cuando corresponde (RF-22)', () {
      expect(vm.callUno(), isFalse); // 4 cartas

      vm.selectCard(_carta(vm, 'c1'));
      vm.playSelectedCard(); // 3 cartas
      vm.selectCard(_carta(vm, 'c4'));
      vm.playSelectedCard(); // 2 cartas, Reversa pendiente
      expect(vm.canCallUno, isFalse);

      vm.confirmReverse();
      expect(vm.canCallUno, isTrue);
      expect(vm.callUno(), isTrue);
      expect(vm.unoCount, 1);
    });

    test('el gesto de lanzar funciona en la mesa nueva (RF-20)', () async {
      final StreamController<SensorSample> acc = StreamController<SensorSample>();
      final StreamController<SensorSample> gyro = StreamController<SensorSample>();
      final GestureViewModel gestos = GestureViewModel(
        gameViewModel: vm,
        accelerometerSamples: acc.stream,
        gyroscopeSamples: gyro.stream,
      );

      vm.selectCard(_carta(vm, 'c1'));
      gyro.add(SensorSample(vmath.Vector3(-6, 0, 0), DateTime(2026)));
      await Future<void>.delayed(Duration.zero);

      expect(vm.topCard!.id, 'c1');
      gestos.dispose();
      await acc.close();
      await gyro.close();
    });

    test('setupSoloGame reinicia el estado de acciones locales', () {
      vm.selectCard(_carta(vm, 'c4'));
      vm.playSelectedCard();
      vm.confirmReverse();
      vm.selectCard(_carta(vm, 'c1'));
      vm.playSelectedCard();
      vm.callUno();
      vm.selectCard(_carta(vm, 'c3'));

      vm.setupSoloGame(botCount: 2, difficulty: 'Normal');

      expect(vm.selectedCard, isNull);
      expect(vm.isClockwise, isTrue);
      expect(vm.isAwaitingReverseConfirmation, isFalse);
      expect(vm.reverseCount, 0);
      expect(vm.unoCount, 0);
    });

    test('setupMultiplayerGame ordena al jugador local primero y conserva nombres reales', () {
      vm.setupMultiplayerGame(
        <PlayerModel>[
          PlayerModel(id: 'host_0', name: 'Laura', seatIndex: 0),
          PlayerModel(id: 'player_1', name: 'Carlos', seatIndex: 1),
          PlayerModel(id: 'player_2', name: 'Sofía', seatIndex: 2),
        ],
        localPlayerId: 'player_1',
      );

      expect(vm.isMultiplayer, isTrue);
      expect(vm.players.map((PlayerModel p) => p.id), <String>['player_1', 'player_2', 'host_0']);
      expect(vm.players.map((PlayerModel p) => p.name), <String>['Carlos', 'Sofía', 'Laura']);
      expect(vm.localHand.length, 4);
      expect(vm.players[1].cardCount, 4);
      expect(vm.players[2].cardCount, 4);
    });
  });

  group('orientacionesDeRivales (RF-19)', () {
    final vmath.Quaternion q1 = vmath.Quaternion.axisAngle(vmath.Vector3(1, 0, 0), 0.5);
    final vmath.Quaternion q2 = vmath.Quaternion.axisAngle(vmath.Vector3(0, 1, 0), 0.5);

    test('usa el id directamente si coincide', () {
      final Map<String, vmath.Quaternion> r = orientacionesDeRivales(
        mesa: <PlayerModel>[
          PlayerModel(id: 'yo', name: 'Yo', seatIndex: 0),
          PlayerModel(id: 'p1', name: 'Ana', seatIndex: 1),
        ],
        jugadoresRed: <PlayerModel>[],
        miId: 'yo',
        orientaciones: <String, vmath.Quaternion>{'p1': q1},
      );
      expect(r['p1'], q1);
    });

    test('empareja por orden de asiento si los ids no coinciden', () {
      final Map<String, vmath.Quaternion> r = orientacionesDeRivales(
        mesa: <PlayerModel>[
          PlayerModel(id: 'local', name: 'Tú', seatIndex: 0),
          PlayerModel(id: 'bot_1', name: 'Bot 1', seatIndex: 1),
          PlayerModel(id: 'bot_2', name: 'Bot 2', seatIndex: 2),
        ],
        jugadoresRed: <PlayerModel>[
          PlayerModel(id: 'player_2', name: 'C', seatIndex: 2),
          PlayerModel(id: 'host_0', name: 'A', seatIndex: 0),
          PlayerModel(id: 'player_1', name: 'B', seatIndex: 1),
        ],
        miId: 'host_0',
        orientaciones: <String, vmath.Quaternion>{'player_1': q1, 'player_2': q2},
      );
      expect(r['bot_1'], q1);
      expect(r['bot_2'], q2);
    });
  });

  group('HudSensoresOverlay (RF-23, RF-24, RNF-06)', () {
    Widget hud({
      required VoidCallback onCalibrar,
      VoidCallback? onLanzar,
      bool puedeLanzar = false,
      bool esperandoReversa = false,
      VoidCallback? onConfirmarReversa,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              HudSensoresOverlay(
                onCalibrar: onCalibrar,
                onLanzarCarta: onLanzar ?? () {},
                onUno: () {},
                puedeLanzar: puedeLanzar,
                esperandoReversa: esperandoReversa,
                onConfirmarReversa: onConfirmarReversa,
              ),
            ],
          ),
        ),
      );
    }

    double opacidadToast(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(find.ancestor(of: find.text('Calibrado'), matching: find.byType(AnimatedOpacity)))
        .opacity;

    testWidgets('calibrar responde a un toque y el feedback dura menos de 1 s', (WidgetTester tester) async {
      int calibraciones = 0;
      await tester.pumpWidget(hud(onCalibrar: () => calibraciones++));

      expect(find.byTooltip('Calibrar: tomar la posición actual como cero'), findsOneWidget);
      expect(opacidadToast(tester), 0);

      await tester.tap(find.byIcon(Icons.center_focus_strong));
      await tester.pump();
      expect(calibraciones, 1);
      expect(opacidadToast(tester), 1);

      await tester.pump(const Duration(milliseconds: 1000));
      expect(opacidadToast(tester), 0);
    });

    testWidgets('"Lanzar Carta" solo funciona con una carta seleccionada', (WidgetTester tester) async {
      int lanzamientos = 0;
      await tester.pumpWidget(hud(onCalibrar: () {}, onLanzar: () => lanzamientos++));
      await tester.tap(find.text('Lanzar Carta'));
      expect(lanzamientos, 0);

      await tester.pumpWidget(hud(onCalibrar: () {}, onLanzar: () => lanzamientos++, puedeLanzar: true));
      await tester.tap(find.text('Lanzar Carta'));
      expect(lanzamientos, 1);
      expect(find.text('¡UNO!'), findsOneWidget);
    });

    testWidgets('la Reversa pendiente tiene su botón táctil', (WidgetTester tester) async {
      int confirmaciones = 0;
      await tester.pumpWidget(hud(
        onCalibrar: () {},
        esperandoReversa: true,
        onConfirmarReversa: () => confirmaciones++,
      ));
      await tester.tap(find.text('Cambiar sentido'));
      expect(confirmaciones, 1);
    });

    testWidgets('en pantalla 5" horizontal el aviso de Reversa queda bajo la barra superior (RNF-16)', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(hud(
        onCalibrar: () {},
        esperandoReversa: true,
        onConfirmarReversa: () {},
      ));

      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(find.text('Cambiar sentido')).dy, greaterThanOrEqualTo(56.0));
    });
  });

  group('ManoTransformada (RF-18, RF-19, RNF-01)', () {
    Matrix4 matriz(WidgetTester tester) => tester
        .widget<Transform>(find.descendant(of: find.byType(ManoTransformada), matching: find.byType(Transform)))
        .transform;

    Widget mano(vmath.Quaternion q) => Directionality(
          textDirection: TextDirection.ltr,
          child: ManoTransformada(
            rotacion: q,
            builder: (_, bool caraVisible) => Text(caraVisible ? 'cara' : 'reverso'),
          ),
        );

    testWidgets('sigue suavemente a la orientación objetivo', (WidgetTester tester) async {
      await tester.pumpWidget(mano(vmath.Quaternion.identity()));
      final vmath.Quaternion objetivo = vmath.Quaternion.axisAngle(vmath.Vector3(1, 0, 0), pi / 2);
      await tester.pumpWidget(mano(objetivo));

      // Tras un frame (~16 ms) se mueve, pero aún no llega: no hay saltos.
      // (El primer tick del ticker siempre tiene dt = 0.)
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final double parcial = matriz(tester).entry(2, 1);
      expect(parcial, greaterThan(0.0));
      expect(parcial, lessThan(0.9));

      // En menos de medio segundo llega al objetivo y el ticker se detiene.
      await tester.pumpAndSettle();
      expect(matriz(tester).entry(2, 1), closeTo(1.0, 0.01));
    });

    testWidgets('muestra el reverso al voltear la mano', (WidgetTester tester) async {
      await tester.pumpWidget(mano(vmath.Quaternion.axisAngle(vmath.Vector3(0, 1, 0), pi)));
      expect(find.text('reverso'), findsOneWidget);
    });

    testWidgets('no reinicia el ticker con un cuaternión sin normalizar equivalente', (WidgetTester tester) async {
      await tester.pumpWidget(mano(vmath.Quaternion.identity()));
      await tester.pumpWidget(mano(vmath.Quaternion(0.0, 0.0, 0.0, 0.95)));
      await tester.pumpAndSettle();
      expect(find.text('cara'), findsOneWidget);
    });
  });

  testWidgets('AnimacionConfirmacion aparece al cantar UNO y se va sola (RF-22)', (WidgetTester tester) async {
    Widget animacion(int uno) => MaterialApp(
          home: Stack(
            children: <Widget>[AnimacionConfirmacion(unoCount: uno, reverseCount: 0, isClockwise: true)],
          ),
        );

    await tester.pumpWidget(animacion(0));
    expect(find.text('¡UNO!'), findsNothing);

    await tester.pumpWidget(animacion(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('¡UNO!'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('¡UNO!'), findsNothing);
  });

  testWidgets('Game3DTableView no muestra Reset, ignora arrastre táctil para simulación y sincroniza landscape', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final Game3DViewModel game3DVM = Game3DViewModel()..setupSoloGame(botCount: 1, difficulty: 'Normal');
    final SensorViewModel sensorVM = SensorViewModel();

    await tester.pumpWidget(
      MaterialApp(
        home: Game3DTableView(
          game3DViewModel: game3DVM,
          sensorViewModel: sensorVM,
          onExit: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Reset'), findsNothing);
    expect(sensorVM.currentOrientation, Orientation.landscape);

    await tester.drag(find.byType(Game3DTableView), const Offset(80, 40), kind: PointerDeviceKind.touch);
    await tester.pump();
    expect(sensorVM.isSimulationMode, isFalse);

    // RF-18: la mano local rota con el sensor incluso en el modo por defecto.
    sensorVM.updateSimulationAngles(30.0, 0.0, 0.0);
    await tester.pump();
    final ManoLocalWidget manoLocal = tester.widget<ManoLocalWidget>(find.byType(ManoLocalWidget));
    expect(manoLocal.rotacion, sensorVM.rotationQuaternion);

    await tester.pumpWidget(const SizedBox.shrink());
    game3DVM.dispose();
    sensorVM.dispose();
  });

  group('ManoRemotaWidget: mostrar cartas al girar la mano', () {
    const List<UnoCard> cartas = <UnoCard>[
      UnoCard(id: 'r1', color: UnoColor.green, type: UnoType.number, number: 4),
    ];

    Widget escena(vmath.Quaternion rotacion) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: ManoRemotaWidget(
                cardCount: 1,
                rotacion: rotacion,
                revealedCards: cartas,
              ),
            ),
          ),
        );

    testWidgets('muestra el reverso cuando la rotación es identidad', (WidgetTester tester) async {
      await tester.pumpWidget(escena(vmath.Quaternion.identity()));
      final CartaUnoWidget carta = tester.widget<CartaUnoWidget>(find.byType(CartaUnoWidget));
      expect(carta.isFaceUp, isFalse);
    });

    testWidgets('muestra el frente de las cartas al rotar 180° en Y', (WidgetTester tester) async {
      await tester.pumpWidget(escena(vmath.Quaternion.axisAngle(vmath.Vector3(0, 1, 0), pi)));
      final CartaUnoWidget carta = tester.widget<CartaUnoWidget>(find.byType(CartaUnoWidget));
      expect(carta.isFaceUp, isTrue);
      expect(carta.card.id, 'r1');
    });
  });
}
