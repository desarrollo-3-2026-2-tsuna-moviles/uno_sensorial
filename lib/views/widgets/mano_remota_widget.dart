import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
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
