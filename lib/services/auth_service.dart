import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/app_user.dart';

/// Servicio que habla con Firebase Auth y Google Sign-In (RF-01 a RF-04).
class AuthService {
  FirebaseAuth get _auth => FirebaseAuth.instance;

  /// Firebase Auth y Google Sign-In solo están configurados para Android e iOS.
  static bool get esPlataformaSoportada =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  // TODO(Santiago): pega aquí el client_id de tipo 3 (Web Client ID) de android/app/google-services.json
  // para evitar DEVELOPER_ERROR en Android al ejecutar `flutter run` (ver docs/GUIA_CONFIGURACION_FIREBASE.md).
  static const String _serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '833561268216-6ms9qv9j0vi8jrerr2jgc23nm49rll69.apps.googleusercontent.com',
  );
  static bool _googleInicializado = false;

  Future<void> _inicializarGoogle() async {
    if (_googleInicializado) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: _serverClientId.isEmpty ? null : _serverClientId,
    );
    _googleInicializado = true;
  }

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

  /// RF-02: iniciar sesión con Google (selector nativo de cuenta + Firebase Auth).
  /// Devuelve null si el usuario canceló el selector.
  Future<AppUser?> iniciarSesionConGoogle() async {
    if (!esPlataformaSoportada) {
      throw FirebaseAuthException(
        code: 'unsupported-platform',
        message: 'Google Sign-In solo está disponible en Android e iOS.',
      );
    }
    await _inicializarGoogle();

    final GoogleSignInAccount cuentaGoogle;
    try {
      cuentaGoogle = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      rethrow;
    }

    final String? idToken = cuentaGoogle.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw FirebaseAuthException(
        code: 'google-config-missing',
        message: 'Falta configurar Google Sign-In en Firebase (SHA-1 / Web Client ID).',
      );
    }

    final OAuthCredential credencial = GoogleAuthProvider.credential(idToken: idToken);
    final UserCredential resultado = await _auth.signInWithCredential(credencial);
    final User? usuario = resultado.user;
    if (usuario == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No se pudo obtener el usuario de Firebase.',
      );
    }
    return _convertir(usuario, cuentaGoogle.displayName);
  }

  /// RF-01: crear cuenta con nombre, correo y contraseña.
  Future<AppUser> registrar(String nombre, String correo, String clave) async {
    final UserCredential credencial = await _auth.createUserWithEmailAndPassword(
      email: correo,
      password: clave,
    );
    final User? user = credencial.user;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'user-not-found',
        message: 'No se pudo crear el usuario en Firebase.',
      );
    }
    try {
      await user.updateDisplayName(nombre);
    } catch (e) {
      // La cuenta ya quedó creada y autenticada; no descartar la sesión si falla el nombre.
      debugPrint('No se pudo actualizar el nombre en Firebase: $e');
    }
    return _convertir(user, nombre);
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

  /// RF-04: cerrar sesión en Firebase y Google.
  Future<void> cerrarSesion() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // Si Firebase no está disponible no hay sesión que cerrar.
    }
    if (esPlataformaSoportada) {
      try {
        await _inicializarGoogle();
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Ignorar si Google Sign-In no tenía sesión activa o falta configuración.
      }
    }
  }

  AppUser _convertir(User usuario, String? nombre) {
    final String candidatoNombre = (nombre ?? '').trim();
    final String candidatoDisplay = (usuario.displayName ?? '').trim();
    final String candidatoCorreo = (usuario.email ?? '').trim().split('@').first.trim();

    String nombreFinal = candidatoNombre;
    if (nombreFinal.isEmpty) nombreFinal = candidatoDisplay;
    if (nombreFinal.isEmpty) nombreFinal = candidatoCorreo;
    if (nombreFinal.isEmpty) nombreFinal = 'Jugador';

    final bool esGoogle = usuario.providerData.any((UserInfo p) => p.providerId == 'google.com');

    return AppUser(
      name: nombreFinal,
      initial: nombreFinal[0].toUpperCase(),
      method: esGoogle ? 'google' : 'firebase',
      uid: usuario.uid,
      email: usuario.email ?? '',
    );
  }

  /// Traduce los errores de Firebase y Google Sign-In a mensajes claros en español.
  static String mensajeDeError(Object error) {
    if (error is GoogleSignInException) {
      switch (error.code) {
        case GoogleSignInExceptionCode.clientConfigurationError:
          return 'Google Sign-In no está configurado correctamente en Firebase (revisa SHA-1 y google-services.json).';
        case GoogleSignInExceptionCode.interrupted:
          return 'Inicio de sesión con Google interrumpido. Intenta de nuevo.';
        case GoogleSignInExceptionCode.uiUnavailable:
          return 'No se pudo mostrar el selector de cuentas de Google.';
        default:
          return 'No se pudo iniciar sesión con Google (${error.code.name}).';
      }
    }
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
          return 'Este método de inicio de sesión no está habilitado en Firebase.';
        case 'account-exists-with-different-credential':
          return 'Ya existe una cuenta con ese correo usando otro método de inicio de sesión.';
        case 'google-config-missing':
          return 'Google Sign-In no está configurado en Firebase. Revisa la guía de configuración.';
        case 'unsupported-platform':
          return 'El inicio de sesión con cuenta solo está disponible en Android e iOS.';
      }
      return 'Error de autenticación (${error.code}).';
    }
    return 'Ocurrió un error inesperado. Intenta de nuevo.';
  }
}
