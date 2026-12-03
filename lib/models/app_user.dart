/// Usuario que usa la app.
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

  /// Clave con la que se guardan sus estadísticas en el dispositivo (RF-05).
  String get idEstadisticas => uid.isNotEmpty ? uid : 'local_$name';
}
