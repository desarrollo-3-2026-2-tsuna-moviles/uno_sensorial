import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/skin_model.dart';
import '../services/local_storage_service.dart';
import 'gesture_viewmodel.dart';

/// ViewModel de Configuración (RF-06, RF-07 y RF-08).
/// Guarda todo en el almacenamiento local para que se conserve al cerrar la app.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({LocalStorageService? storage}) : _storage = storage ?? LocalStorageService() {
    cargar();
  }

  final LocalStorageService _storage;

  // Valores de fábrica
  static const double volumenDefecto = 0.7;
  static const double sensibilidadDefecto = 5.0; // escala de 1 a 10

  // Umbrales base del GestureService (los mismos que trae por defecto)
  static const double umbralBaseInclinacion = 4.0;
  static const double umbralBaseSacudida = 7.0;
  static const double umbralBaseGiro = pi / 2;

  // RF-07: sonido
  bool musicaActiva = true;
  bool efectosActivos = true;
  double volumenMusica = volumenDefecto;
  double volumenEfectos = volumenDefecto;

  // RF-08: sensibilidad (1 = poco sensible, 10 = muy sensible)
  double sensibilidadInclinacion = sensibilidadDefecto;
  double sensibilidadSacudida = sensibilidadDefecto;
  double sensibilidadGiro = sensibilidadDefecto;

  // RF-06: skins
  String reversoId = 'clasico';
  String tapeteId = 'verde';

  /// Lee los valores guardados (si no hay nada guardado usa los de fábrica).
  void cargar() {
    musicaActiva = _storage.leerAjuste('musicaActiva', true) as bool;
    efectosActivos = _storage.leerAjuste('efectosActivos', true) as bool;
    volumenMusica = (_storage.leerAjuste('volumenMusica', volumenDefecto) as num).toDouble();
    volumenEfectos = (_storage.leerAjuste('volumenEfectos', volumenDefecto) as num).toDouble();

    sensibilidadInclinacion =
        (_storage.leerAjuste('sensibilidadInclinacion', sensibilidadDefecto) as num).toDouble();
    sensibilidadSacudida =
        (_storage.leerAjuste('sensibilidadSacudida', sensibilidadDefecto) as num).toDouble();
    sensibilidadGiro = (_storage.leerAjuste('sensibilidadGiro', sensibilidadDefecto) as num).toDouble();

    reversoId = _storage.leerAjuste('reversoId', 'clasico') as String;
    tapeteId = _storage.leerAjuste('tapeteId', 'verde') as String;
    _aplicarSkins();
    notifyListeners();
  }

  // ---------------------------------------------------------------- RF-07

  void cambiarMusicaActiva(bool valor) {
    musicaActiva = valor;
    _storage.guardarAjuste('musicaActiva', valor);
    notifyListeners();
  }

  void cambiarEfectosActivos(bool valor) {
    efectosActivos = valor;
    _storage.guardarAjuste('efectosActivos', valor);
    notifyListeners();
  }

  void cambiarVolumenMusica(double valor) {
    volumenMusica = valor;
    _storage.guardarAjuste('volumenMusica', valor);
    notifyListeners();
  }

  void cambiarVolumenEfectos(double valor) {
    volumenEfectos = valor;
    _storage.guardarAjuste('volumenEfectos', valor);
    notifyListeners();
  }

  // ---------------------------------------------------------------- RF-08

  void cambiarSensibilidadInclinacion(double valor) {
    sensibilidadInclinacion = valor;
    _storage.guardarAjuste('sensibilidadInclinacion', valor);
    notifyListeners();
  }

  void cambiarSensibilidadSacudida(double valor) {
    sensibilidadSacudida = valor;
    _storage.guardarAjuste('sensibilidadSacudida', valor);
    notifyListeners();
  }

  void cambiarSensibilidadGiro(double valor) {
    sensibilidadGiro = valor;
    _storage.guardarAjuste('sensibilidadGiro', valor);
    notifyListeners();
  }

  /// Vuelve la sensibilidad a los valores de fábrica.
  void restablecerSensibilidad() {
    cambiarSensibilidadInclinacion(sensibilidadDefecto);
    cambiarSensibilidadSacudida(sensibilidadDefecto);
    cambiarSensibilidadGiro(sensibilidadDefecto);
  }

  /// Convierte la sensibilidad (1..10) en umbral: más sensibilidad = umbral más bajo.
  /// Con 5 queda igual al valor base; con 10 queda a la mitad; con 1 sube un 40 %.
  double calcularUmbral(double umbralBase, double sensibilidad) {
    return umbralBase * (1.5 - sensibilidad / 10);
  }

  /// Aplica la sensibilidad guardada a los gestos de la partida.
  void aplicarAGestos(GestureViewModel gestos) {
    gestos.throwThreshold = calcularUmbral(umbralBaseInclinacion, sensibilidadInclinacion);
    gestos.unoShakeThreshold = calcularUmbral(umbralBaseSacudida, sensibilidadSacudida);
    gestos.twistAngleThreshold = calcularUmbral(umbralBaseGiro, sensibilidadGiro);
  }

  // ---------------------------------------------------------------- RF-06

  void elegirReverso(String id) {
    reversoId = id;
    _storage.guardarAjuste('reversoId', id);
    _aplicarSkins();
    notifyListeners();
  }

  void elegirTapete(String id) {
    tapeteId = id;
    _storage.guardarAjuste('tapeteId', id);
    _aplicarSkins();
    notifyListeners();
  }

  void _aplicarSkins() {
    CatalogoSkins.reversoActual = CatalogoSkins.buscarReverso(reversoId);
    CatalogoSkins.tapeteActual = CatalogoSkins.buscarTapete(tapeteId);
  }
}
