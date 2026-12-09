/// Usuario que usa la app.
/// - method 'google': inició sesión con Google a través de Firebase Auth.
/// - method 'firebase': tiene cuenta (correo y contraseña) en Firebase Auth.
/// - method 'local': juega sin cuenta (solo red local).
class AppUser {
  final String name;
  final String initial;
  final String method;
  final String uid; // id de Firebase (vacío si es local)
  final String email; // correo (vacío si es local)

  const AppUser({
    required this.name,
    required this.initial,
    required this.method,
    this.uid = '',
    this.email = '',
  });

  /// Indica si el usuario tiene sesión autenticada en Firebase (correo o Google).
  bool get tieneCuenta => method == 'firebase' || method == 'google';

  /// Clave con la que se guardan sus estadísticas en el dispositivo (RF-05).
  String get idEstadisticas => uid.isNotEmpty ? uid : 'local_$name';
}
