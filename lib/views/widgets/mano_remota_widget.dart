import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../../models/card_model.dart';
import 'mano_transformada.dart';
import 'vr_player_widgets.dart';

/// RF-19: mano de un rival con transformación visual en tiempo real.
///
/// Gira según el vector de orientación que su teléfono envía por la red (20 Hz)
/// y se interpola a 60 FPS para que el movimiento se vea fluido (RNF-01).
/// Si el rival voltea su teléfono para mostrar su mano y envía sus cartas,
/// se muestran boca arriba al girar hacia la mesa.
class ManoRemotaWidget extends StatelessWidget {
  const ManoRemotaWidget({
    super.key,
    required this.cardCount,
    required this.rotacion,
    this.revealedCards = const <UnoCard>[],
  });

  final int cardCount;

  /// Orientación remota del rival (identidad si aún no llega ninguna).
  final vmath.Quaternion rotacion;

  /// Cartas reveladas si el rival volteó su teléfono para mostrarlas.
  final List<UnoCard> revealedCards;

  static const Size size = OpponentHandFan.size;

  @override
  Widget build(BuildContext context) {
    final Matrix4 antes = Matrix4.identity()..setEntry(3, 2, 0.0015);

    return ManoTransformada(
      rotacion: rotacion,
      antes: antes,
      alignment: Alignment.bottomCenter,
      builder: (BuildContext context, bool caraVisible) {
        final bool mostrarFrente = !caraVisible && revealedCards.isNotEmpty;
        return Transform.flip(
          flipX: mostrarFrente,
          child: OpponentHandFan(
            cardCount: cardCount,
            revealedCards: revealedCards,
            isFaceUp: mostrarFrente,
          ),
        );
      },
    );
  }
}
