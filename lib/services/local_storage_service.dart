import 'package:hive_flutter/hive_flutter.dart';

/// Capa de almacenamiento local con Hive (RF-05 a RF-08).
///
/// Usa dos "cajas" (box) de Hive:
/// - 'estadisticas': guarda las estadísticas de cada usuario (clave = id del usuario).
/// - 'ajustes': guarda sonido, sensibilidad y skins (clave = nombre del ajuste).
class LocalStorageService {
  static const String cajaEstadisticas = 'estadisticas';
  static const String cajaAjustes = 'ajustes';

  /// Se llama UNA vez en main() antes de runApp().
  static Future<void> inicializar() async {
    await Hive.initFlutter();
    await Hive.openBox<dynamic>(cajaEstadisticas);
    await Hive.openBox<dynamic>(cajaAjustes);
  }

  /// Si las cajas no están abiertas (por ejemplo en los tests) no se guarda nada.
  bool get estaListo => Hive.isBoxOpen(cajaEstadisticas) && Hive.isBoxOpen(cajaAjustes);

  // ---------------------------------------------------------------- estadísticas

  Map<String, dynamic>? leerEstadisticas(String idUsuario) {
    if (!estaListo) return null;
    final dynamic datos = Hive.box<dynamic>(cajaEstadisticas).get(idUsuario);
    if (datos == null) return null;
    return Map<String, dynamic>.from(datos as Map);
  }

  Future<void> guardarEstadisticas(String idUsuario, Map<String, dynamic> datos) async {
    if (!estaListo) return;
    await Hive.box<dynamic>(cajaEstadisticas).put(idUsuario, datos);
  }

  Future<void> borrarEstadisticas(String idUsuario) async {
    if (!estaListo) return;
    await Hive.box<dynamic>(cajaEstadisticas).delete(idUsuario);
  }

  // ---------------------------------------------------------------- ajustes

  dynamic leerAjuste(String clave, dynamic valorPorDefecto) {
    if (!estaListo) return valorPorDefecto;
    return Hive.box<dynamic>(cajaAjustes).get(clave, defaultValue: valorPorDefecto);
  }

  Future<void> guardarAjuste(String clave, dynamic valor) async {
    if (!estaListo) return;
    await Hive.box<dynamic>(cajaAjustes).put(clave, valor);
  }
}
