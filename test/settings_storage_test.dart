import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:uno_game/engine/uno_rules_engine.dart';
import 'package:uno_game/models/app_user.dart';
import 'package:uno_game/models/skin_model.dart';
import 'package:uno_game/services/auth_service.dart';
import 'package:uno_game/services/local_storage_service.dart';
import 'package:uno_game/services/stats_service.dart';
import 'package:uno_game/viewmodels/auth_viewmodel.dart';
import 'package:uno_game/viewmodels/settings_viewmodel.dart';
import 'package:uno_game/views/estadisticas_view.dart';

class _FakeAuthService extends AuthService {
  Future<AppUser?> Function()? onGoogleSignIn;
  Future<AppUser> Function(String correo, String clave)? onSignIn;

  @override
  Future<AppUser?> iniciarSesionConGoogle() async {
    if (onGoogleSignIn != null) return onGoogleSignIn!();
    return const AppUser(
      name: 'Usuario Google',
      initial: 'U',
      method: 'google',
      uid: 'google_123',
      email: 'usuario@gmail.com',
    );
  }

  @override
  Future<AppUser> iniciarSesion(String correo, String clave) async {
    if (onSignIn != null) return onSignIn!(correo, clave);
    return AppUser(name: 'Test', initial: 'T', method: 'firebase', uid: 'uid_1', email: correo);
  }
}

void main() {
  tearDown(() {
    CatalogoSkins.reversoActual = CatalogoSkins.reversos[0];
    CatalogoSkins.tapeteActual = CatalogoSkins.tapetes[0];
  });

  test('RF-05: PlayerStats se convierte a mapa y vuelve igual con tipos seguros', () {
    const PlayerStats original = PlayerStats(gamesPlayed: 10, wins: 6, losses: 4, currentStreak: 2, bestStreak: 3);
    final PlayerStats copia = PlayerStats.fromMap(original.toMap());

    expect(copia.gamesPlayed, 10);
    expect(copia.wins, 6);
    expect(copia.losses, 4);
    expect(copia.currentStreak, 2);
    expect(copia.bestStreak, 3);

    final PlayerStats parcial = PlayerStats.fromMap(<String, dynamic>{'wins': 3.0});
    expect(parcial.gamesPlayed, 0);
    expect(parcial.wins, 3);
  });

  test('RF-07/RF-08: sin datos guardados se usan los valores de fábrica', () {
    final SettingsViewModel ajustes = SettingsViewModel();

    expect(ajustes.musicaActiva, isTrue);
    expect(ajustes.volumenMusica, SettingsViewModel.volumenDefecto);
    expect(ajustes.sensibilidadSacudida, SettingsViewModel.sensibilidadDefecto);
  });

  test('RF-08: más sensibilidad = umbral más bajo, clamp 1..10 y restablecer', () {
    final SettingsViewModel ajustes = SettingsViewModel();

    expect(ajustes.calcularUmbral(4.0, 5), closeTo(4.0, 0.001));
    expect(ajustes.calcularUmbral(4.0, 10), lessThan(4.0));
    expect(ajustes.calcularUmbral(4.0, 1), greaterThan(4.0));
    expect(ajustes.calcularUmbral(4.0, 99), closeTo(ajustes.calcularUmbral(4.0, 10), 0.001));
    expect(ajustes.calcularUmbral(4.0, -5), closeTo(ajustes.calcularUmbral(4.0, 1), 0.001));

    ajustes.cambiarSensibilidadGiro(9);
    ajustes.restablecerSensibilidad();
    expect(ajustes.sensibilidadGiro, SettingsViewModel.sensibilidadDefecto);
  });

  test('RF-06: elegir un skin cambia el skin actual', () {
    final SettingsViewModel ajustes = SettingsViewModel();

    ajustes.elegirReverso('azul');
    ajustes.elegirTapete('rojo');

    expect(CatalogoSkins.reversoActual.id, 'azul');
    expect(CatalogoSkins.tapeteActual.id, 'rojo');
  });

  group('Persistencia real con Hive (RF-05..RF-08, RNF-11)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('uno_hive_test_');
      Hive.init(tempDir.path);
      await Hive.openBox<dynamic>(LocalStorageService.cajaEstadisticas);
      await Hive.openBox<dynamic>(LocalStorageService.cajaAjustes);
    });

    tearDown(() async {
      await Hive.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('RF-05: StatsService persiste y recarga estadísticas por usuario en Hive', () {
      final LocalStorageService storage = LocalStorageService();
      expect(storage.estaListo, isTrue);

      final StatsService stats1 = StatsService(storage: storage);
      stats1.recordGameResult(
        userId: 'uid_santiago',
        result: GameResultRecord(
          winnerId: 'uid_santiago',
          winnerName: 'Santiago',
          localPlayerId: 'uid_santiago',
          localPlayerWon: true,
          playerCount: 2,
          turnsPlayed: 12,
          playedAt: DateTime(2026, 12, 9),
          standings: const <PlayerStanding>[],
        ),
      );

      final StatsService stats2 = StatsService(storage: storage);
      final PlayerStats cargadas = stats2.getStats('uid_santiago');
      expect(cargadas.gamesPlayed, 1);
      expect(cargadas.wins, 1);
      expect(cargadas.currentStreak, 1);
      expect(stats2.getStats('otro_usuario').gamesPlayed, 0);
    });

    test('RNF-11: SettingsViewModel aísla y persiste preferencias y skins por usuario', () {
      final LocalStorageService storage = LocalStorageService();
      final SettingsViewModel ajustes = SettingsViewModel(storage: storage, userId: 'user_a');

      ajustes.elegirReverso('morado');
      ajustes.cambiarMusicaActiva(false);
      ajustes.cambiarSensibilidadInclinacion(9);

      // Al cambiar a otro usuario, no hereda los ajustes del usuario A.
      ajustes.cambiarUsuario('user_b');
      expect(ajustes.reversoId, 'clasico');
      expect(ajustes.musicaActiva, isTrue);
      expect(ajustes.sensibilidadInclinacion, SettingsViewModel.sensibilidadDefecto);
      expect(CatalogoSkins.reversoActual.id, 'clasico');

      // Al volver al usuario A (incluso en una nueva instancia), recupera sus datos de Hive.
      final SettingsViewModel recargado = SettingsViewModel(storage: storage, userId: 'user_a');
      expect(recargado.reversoId, 'morado');
      expect(recargado.musicaActiva, isFalse);
      expect(recargado.sensibilidadInclinacion, 9.0);
      expect(CatalogoSkins.reversoActual.id, 'morado');
    });
  });

  group('AuthViewModel (Google Sign-In, validaciones y ciclo de vida)', () {
    test('valida nombre, correo, contraseña y confirmación', () {
      final AuthViewModel vm = AuthViewModel(servicio: _FakeAuthService());
      expect(vm.validarNombre('ab'), isNotNull);
      expect(vm.validarNombre('Santiago'), isNull);
      expect(vm.validarCorreo('invalido'), isNotNull);
      expect(vm.validarCorreo('santiago@correo.com'), isNull);
      expect(vm.validarClave('12345'), isNotNull);
      expect(vm.validarClave('123456'), isNull);
      expect(vm.validarConfirmacion('123456', '654321'), isNotNull);
      expect(vm.validarConfirmacion('123456', '123456'), isNull);
      vm.dispose();
    });

    test('Google Sign-In exitoso devuelve AppUser con method google', () async {
      final AuthViewModel vm = AuthViewModel(servicio: _FakeAuthService());
      final AppUser? user = await vm.iniciarSesionConGoogle();

      expect(user, isNotNull);
      expect(user!.method, 'google');
      expect(user.tieneCuenta, isTrue);
      expect(vm.cargando, isFalse);
      expect(vm.mensajeError, isEmpty);
      vm.dispose();
    });

    test('Google Sign-In cancelado devuelve null sin mensaje de error', () async {
      final _FakeAuthService fake = _FakeAuthService()..onGoogleSignIn = () async => null;
      final AuthViewModel vm = AuthViewModel(servicio: fake);
      final AppUser? user = await vm.iniciarSesionConGoogle();

      expect(user, isNull);
      expect(vm.cargando, isFalse);
      expect(vm.mensajeError, isEmpty);
      vm.dispose();
    });

    test('Google Sign-In con error de Firebase mapea el mensaje', () async {
      final _FakeAuthService fake = _FakeAuthService()
        ..onGoogleSignIn = () async {
          throw FirebaseAuthException(code: 'network-request-failed');
        };
      final AuthViewModel vm = AuthViewModel(servicio: fake);
      final AppUser? user = await vm.iniciarSesionConGoogle();

      expect(user, isNull);
      expect(vm.cargando, isFalse);
      expect(vm.mensajeError, contains('conexión'));
      vm.dispose();
    });

    test('no lanza error si AuthViewModel se hace dispose mientras espera respuesta', () async {
      final Completer<AppUser?> completer = Completer<AppUser?>();
      final _FakeAuthService fake = _FakeAuthService()..onGoogleSignIn = () => completer.future;
      final AuthViewModel vm = AuthViewModel(servicio: fake);

      final Future<AppUser?> pending = vm.iniciarSesionConGoogle();
      vm.dispose();
      completer.complete(const AppUser(name: 'Late', initial: 'L', method: 'google', uid: 'g1'));

      final AppUser? result = await pending;
      expect(result?.name, 'Late');
    });
  });

  testWidgets('RNF-16: EstadisticasView no hace overflow en pantalla angosta (320px)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final StatsService statsService = StatsService();
    statsService.recordGameResult(
      userId: 'u1',
      result: GameResultRecord(
        winnerId: 'u1',
        winnerName: 'Santiago',
        localPlayerId: 'u1',
        localPlayerWon: true,
        playerCount: 2,
        turnsPlayed: 8,
        playedAt: DateTime(2026, 12, 9),
        standings: const <PlayerStanding>[],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EstadisticasView(
          userName: 'Santiago Montoya',
          idEstadisticas: 'u1',
          statsService: statsService,
          onBack: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Partidas jugadas'), findsOneWidget);
    expect(find.text('Mejor racha'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
