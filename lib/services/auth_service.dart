import 'package:firebase_auth/firebase_auth.dart';
import '../models/app_user.dart';

/// Servicio que habla con Firebase Auth (RF-01 a RF-04).
class AuthService {
  FirebaseAuth get _auth => FirebaseAuth.instance;

  /// RF-04: si el usuario ya había iniciado sesión, Firebase lo recuerda.
  /// Devuelve null si no hay sesión o si Firebase no está disponible.
  AppUser? usuarioActual() {
    try {
      final User? usuario = _auth.currentUser;
      if (usuario == null) return null;
      return _convertir(usuario, null);
    } catch (_) {
      return null;
    }
  }

  /// RF-01: crear cuenta con nombre, correo y contraseña.
  Future<AppUser> registrar(String nombre, String correo, String clave) async {
    final UserCredential credencial = await _auth.createUserWithEmailAndPassword(
      email: correo,
      password: clave,
    );
    await credencial.user!.updateDisplayName(nombre);
    return _convertir(credencial.user!, nombre);
  }

  /// RF-02: iniciar sesión con correo y contraseña.
  Future<AppUser> iniciarSesion(String correo, String clave) async {
    final UserCredential credencial = await _auth.signInWithEmailAndPassword(
      email: correo,
      password: clave,
    );
    return _convertir(credencial.user!, null);
  }

  /// RF-03: enviar correo para restablecer la contraseña.
  Future<void> recuperarClave(String correo) async {
    await _auth.sendPasswordResetEmail(email: correo);
  }

  /// RF-04: cerrar sesión.
  Future<void> cerrarSesion() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // Si Firebase no está disponible no hay sesión que cerrar.
    }
  }

  AppUser _convertir(User usuario, String? nombre) {
    String nombreFinal = nombre ?? usuario.displayName ?? '';
    if (nombreFinal.isEmpty) {
      // Si no tiene nombre se usa la parte del correo antes de la @
      nombreFinal = (usuario.email ?? 'Jugador').split('@').first;
    }
    return AppUser(
      name: nombreFinal,
      initial: nombreFinal[0].toUpperCase(),
      method: 'firebase',
      uid: usuario.uid,
      email: usuario.email ?? '',
    );
  }

  /// Traduce los errores de Firebase a mensajes claros en español.
  static String mensajeDeError(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'El correo no tiene un formato válido.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Correo o contraseña incorrectos.';
        case 'email-already-in-use':
          return 'Ya existe una cuenta con ese correo.';
        case 'weak-password':
          return 'La contraseña debe tener mínimo 6 caracteres.';
        case 'network-request-failed':
          return 'No hay conexión a internet. Revisa tu red e intenta de nuevo.';
        case 'too-many-requests':
          return 'Demasiados intentos. Espera un momento e intenta de nuevo.';
        case 'user-disabled':
          return 'Esta cuenta fue deshabilitada.';
        case 'operation-not-allowed':
          return 'El inicio con correo no está habilitado en Firebase.';
      }
      return 'Error de autenticación (${error.code}).';
    }
    return 'Ocurrió un error inesperado. Intenta de nuevo.';
  }
}
