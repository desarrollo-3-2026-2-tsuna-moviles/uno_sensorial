import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../../models/player_model.dart';
import 'mano_transformada.dart';
import 'vr_player_widgets.dart';

/// RF-19: mano de un rival con transformación visual en tiempo real.
///
/// Gira según el vector de orientación que su teléfono envía por la red (20 Hz)
/// y se interpola a 60 FPS para que el movimiento se vea fluido (RNF-01).
/// Las cartas del rival siempre se ven boca abajo.
class ManoRemotaWidget extends StatelessWidget {
  const ManoRemotaWidget({
    super.key,
    required this.cardCount,
    required this.rotacion,
  });

  final int cardCount;

  /// Orientación remota del rival (identidad si aún no llega ninguna).
  final vmath.Quaternion rotacion;

  static const Size size = OpponentHandFan.size;

  @override
  Widget build(BuildContext context) {
    final Matrix4 antes = Matrix4.identity()..setEntry(3, 2, 0.0015);

    return ManoTransformada(
      rotacion: rotacion,
      antes: antes,
      alignment: Alignment.bottomCenter,
      builder: (BuildContext context, bool caraVisible) => OpponentHandFan(cardCount: cardCount),
    );
  }
}

/// Asigna a cada rival de la mesa la orientación de su teléfono.
///
/// - Si el rival de la mesa tiene el mismo id que un jugador de la red, se usa directamente.
/// - Si no (por ejemplo, mientras la partida en red use jugadores de relleno),
///   se emparejan por orden de asiento: el 1.º rival de la mesa con el 1.º
///   jugador remoto, y así sucesivamente.
///
/// [mesa] tiene al jugador local en la posición 0, como en `VrTableScene`.
Map<String, vmath.Quaternion> orientacionesDeRivales({
  required List<PlayerModel> mesa,
  required List<PlayerModel> jugadoresRed,
  required String miId,
  required Map<String, vmath.Quaternion> orientaciones,
}) {
  final Map<String, vmath.Quaternion> resultado = <String, vmath.Quaternion>{};
  if (mesa.length <= 1 || orientaciones.isEmpty) return resultado;

  final List<PlayerModel> rivalesMesa = mesa.sublist(1);
  final List<PlayerModel> remotos = jugadoresRed.where((PlayerModel p) => p.id != miId).toList()
    ..sort((PlayerModel a, PlayerModel b) => a.seatIndex.compareTo(b.seatIndex));

  for (int i = 0; i < rivalesMesa.length; i++) {
    final String idMesa = rivalesMesa[i].id;
    final vmath.Quaternion? directa = orientaciones[idMesa];
    if (directa != null) {
      resultado[idMesa] = directa;
    } else if (i < remotos.length) {
      final vmath.Quaternion? porAsiento = orientaciones[remotos[i].id];
      if (porAsiento != null) resultado[idMesa] = porAsiento;
    }
  }
  return resultado;
}
