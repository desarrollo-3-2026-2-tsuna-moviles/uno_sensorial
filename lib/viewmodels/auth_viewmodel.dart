import 'package:flutter/foundation.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';

/// ViewModel de Login, Registro y Recuperar contraseña (RF-01 a RF-03).
/// Las vistas solo muestran lo que dice este ViewModel (RNF-12).
class AuthViewModel extends ChangeNotifier {
  AuthViewModel({AuthService? servicio}) : _servicio = servicio ?? AuthService();

  final AuthService _servicio;

  bool cargando = false;
  String mensajeError = '';
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notificar() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------- validaciones

  String? validarNombre(String nombre) {
    if (nombre.trim().isEmpty) return 'Ingresa tu nombre de jugador';
    if (nombre.trim().length < 3) return 'Mínimo 3 caracteres';
    return null;
  }

  String? validarCorreo(String correo) {
    if (correo.trim().isEmpty) return 'Ingresa tu correo';
    final RegExp formato = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!formato.hasMatch(correo.trim())) return 'Correo no válido';
    return null;
  }

  String? validarClave(String clave) {
    if (clave.isEmpty) return 'Ingresa tu contraseña';
    if (clave.length < 6) return 'Mínimo 6 caracteres';
    return null;
  }

  String? validarConfirmacion(String clave, String confirmacion) {
    if (confirmacion.isEmpty) return 'Confirma tu contraseña';
    if (clave != confirmacion) return 'Las contraseñas no coinciden';
    return null;
  }

  // ---------------------------------------------------------------- acciones

  /// RF-02: iniciar sesión con Google. Devuelve null si el usuario canceló o hubo error.
  Future<AppUser?> iniciarSesionConGoogle() async {
    if (cargando) return null;
    _empezar();
    try {
      final AppUser? usuario = await _servicio.iniciarSesionConGoogle();
      _terminar('');
      return usuario;
    } catch (e) {
      _terminar(AuthService.mensajeDeError(e));
      return null;
    }
  }

  /// RF-02. Devuelve el usuario si todo salió bien, o null si hubo error.
  Future<AppUser?> iniciarSesion(String correo, String clave) async {
    if (cargando) return null;
    _empezar();
    try {
      final AppUser usuario = await _servicio.iniciarSesion(correo.trim(), clave);
      _terminar('');
      return usuario;
    } catch (e) {
      _terminar(AuthService.mensajeDeError(e));
      return null;
    }
  }

  /// RF-01.
  Future<AppUser?> registrar(String nombre, String correo, String clave) async {
    if (cargando) return null;
    _empezar();
    try {
      final AppUser usuario = await _servicio.registrar(nombre.trim(), correo.trim(), clave);
      _terminar('');
      return usuario;
    } catch (e) {
      _terminar(AuthService.mensajeDeError(e));
      return null;
    }
  }

  /// RF-03. Devuelve true si el correo se envió.
  Future<bool> recuperarClave(String correo) async {
    if (cargando) return false;
    _empezar();
    try {
      await _servicio.recuperarClave(correo.trim());
      _terminar('');
      return true;
    } catch (e) {
      _terminar(AuthService.mensajeDeError(e));
      return false;
    }
  }

  void limpiarError() {
    if (mensajeError.isEmpty) return;
    mensajeError = '';
    _notificar();
  }

  void _empezar() {
    cargando = true;
    mensajeError = '';
    _notificar();
  }

  void _terminar(String error) {
    cargando = false;
    mensajeError = error;
    _notificar();
  }
}
