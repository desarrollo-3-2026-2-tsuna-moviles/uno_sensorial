import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/skin_model.dart';
import '../services/local_storage_service.dart';
import 'gesture_viewmodel.dart';

/// ViewModel de Configuración (RF-06 a RF-08, RNF-11).
/// Guarda los ajustes por usuario en el almacenamiento local para que se conserven al cerrar la app.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({LocalStorageService? storage, String userId = 'default'})
      : _storage = storage ?? LocalStorageService(),
        _userId = userId.isEmpty ? 'default' : userId {
    cargar();
  }

  final LocalStorageService _storage;
  String _userId;

  String _clave(String nombre) => '$_userId:$nombre';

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

  /// RNF-11: cambia el usuario activo y recarga sus preferencias y skins.
  void cambiarUsuario(String userId) {
    final String nuevoId = userId.isEmpty ? 'default' : userId;
    if (nuevoId == _userId) return;
    _userId = nuevoId;
    cargar();
  }

  /// Lee los valores guardados del usuario actual (si no hay nada guardado usa los de fábrica).
  void cargar() {
    final dynamic rawMusica = _storage.leerAjuste(_clave('musicaActiva'), true);
    musicaActiva = rawMusica is bool ? rawMusica : true;

    final dynamic rawEfectos = _storage.leerAjuste(_clave('efectosActivos'), true);
    efectosActivos = rawEfectos is bool ? rawEfectos : true;

    final dynamic rawVolMusica = _storage.leerAjuste(_clave('volumenMusica'), volumenDefecto);
    volumenMusica = rawVolMusica is num ? rawVolMusica.toDouble().clamp(0.0, 1.0) : volumenDefecto;

    final dynamic rawVolEfectos = _storage.leerAjuste(_clave('volumenEfectos'), volumenDefecto);
    volumenEfectos = rawVolEfectos is num ? rawVolEfectos.toDouble().clamp(0.0, 1.0) : volumenDefecto;

    final dynamic rawInc = _storage.leerAjuste(_clave('sensibilidadInclinacion'), sensibilidadDefecto);
    sensibilidadInclinacion = rawInc is num ? rawInc.toDouble().clamp(1.0, 10.0) : sensibilidadDefecto;

    final dynamic rawSac = _storage.leerAjuste(_clave('sensibilidadSacudida'), sensibilidadDefecto);
    sensibilidadSacudida = rawSac is num ? rawSac.toDouble().clamp(1.0, 10.0) : sensibilidadDefecto;

    final dynamic rawGiro = _storage.leerAjuste(_clave('sensibilidadGiro'), sensibilidadDefecto);
    sensibilidadGiro = rawGiro is num ? rawGiro.toDouble().clamp(1.0, 10.0) : sensibilidadDefecto;

    final dynamic rawReverso = _storage.leerAjuste(_clave('reversoId'), 'clasico');
    reversoId = rawReverso is String ? rawReverso : 'clasico';

    final dynamic rawTapete = _storage.leerAjuste(_clave('tapeteId'), 'verde');
    tapeteId = rawTapete is String ? rawTapete : 'verde';

    _aplicarSkins();
    notifyListeners();
  }

  // ---------------------------------------------------------------- RF-07

  void cambiarMusicaActiva(bool valor) {
    musicaActiva = valor;
    _storage.guardarAjuste(_clave('musicaActiva'), valor);
    notifyListeners();
  }

  void cambiarEfectosActivos(bool valor) {
    efectosActivos = valor;
    _storage.guardarAjuste(_clave('efectosActivos'), valor);
    notifyListeners();
  }

  void cambiarVolumenMusica(double valor) {
    volumenMusica = valor.clamp(0.0, 1.0);
    _storage.guardarAjuste(_clave('volumenMusica'), volumenMusica);
    notifyListeners();
  }

  void cambiarVolumenEfectos(double valor) {
    volumenEfectos = valor.clamp(0.0, 1.0);
    _storage.guardarAjuste(_clave('volumenEfectos'), volumenEfectos);
    notifyListeners();
  }

  // ---------------------------------------------------------------- RF-08

  void cambiarSensibilidadInclinacion(double valor) {
    sensibilidadInclinacion = valor.clamp(1.0, 10.0);
    _storage.guardarAjuste(_clave('sensibilidadInclinacion'), sensibilidadInclinacion);
    notifyListeners();
  }

  void cambiarSensibilidadSacudida(double valor) {
    sensibilidadSacudida = valor.clamp(1.0, 10.0);
    _storage.guardarAjuste(_clave('sensibilidadSacudida'), sensibilidadSacudida);
    notifyListeners();
  }

  void cambiarSensibilidadGiro(double valor) {
    sensibilidadGiro = valor.clamp(1.0, 10.0);
    _storage.guardarAjuste(_clave('sensibilidadGiro'), sensibilidadGiro);
    notifyListeners();
  }

  /// Vuelve la sensibilidad a los valores de fábrica.
  void restablecerSensibilidad() {
    sensibilidadInclinacion = sensibilidadDefecto;
    sensibilidadSacudida = sensibilidadDefecto;
    sensibilidadGiro = sensibilidadDefecto;
    _storage.guardarAjuste(_clave('sensibilidadInclinacion'), sensibilidadDefecto);
    _storage.guardarAjuste(_clave('sensibilidadSacudida'), sensibilidadDefecto);
    _storage.guardarAjuste(_clave('sensibilidadGiro'), sensibilidadDefecto);
    notifyListeners();
  }

  /// Convierte la sensibilidad (1..10) en umbral: más sensibilidad = umbral más bajo.
  /// Con 5 queda igual al valor base; con 10 queda a la mitad; con 1 sube un 40 %.
  double calcularUmbral(double umbralBase, double sensibilidad) {
    final double s = sensibilidad.clamp(1.0, 10.0);
    return umbralBase * (1.5 - s / 10);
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
    _storage.guardarAjuste(_clave('reversoId'), id);
    _aplicarSkins();
    notifyListeners();
  }

  void elegirTapete(String id) {
    tapeteId = id;
    _storage.guardarAjuste(_clave('tapeteId'), id);
    _aplicarSkins();
    notifyListeners();
  }

  void _aplicarSkins() {
    CatalogoSkins.reversoActual = CatalogoSkins.buscarReverso(reversoId);
    CatalogoSkins.tapeteActual = CatalogoSkins.buscarTapete(tapeteId);
  }
}
