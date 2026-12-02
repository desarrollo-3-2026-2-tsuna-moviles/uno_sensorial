import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../../models/card_model.dart';
import 'mano_transformada.dart';
import 'mano_vr_widget.dart';

/// RF-18: mano del jugador local con transformación visual de inclinación y
/// rotación. Gira suavemente según los ángulos X, Y, Z del sensor.
///
/// La mano está inclinada hacia el jugador (como si la sostuviera) y sobre esa
/// postura base se aplica la orientación del sensor, suavizada a 60 FPS.
class ManoLocalWidget extends StatelessWidget {
  const ManoLocalWidget({
    super.key,
    required this.cards,
    required this.rotacion,
    required this.onPlayCard,
    this.isHandSelected = false,
    this.escala = 1.0,
    this.selectedCardId,
    this.onSelectCard,
  });

  final List<UnoCard> cards;

  /// Orientación del sensor (identidad = mano en reposo).
  final vmath.Quaternion rotacion;

  final void Function(UnoCard card) onPlayCard;
  final bool isHandSelected;
  final double escala;
  final String? selectedCardId;
  final void Function(UnoCard card)? onSelectCard;

  /// Inclinación base de la mano hacia el jugador (rad).
  static const double inclinacionBase = -0.45;

  /// Intensidad de la perspectiva (cuanto mayor, más "profundidad").
  static const double perspectiva = 0.0012;

  @override
  Widget build(BuildContext context) {
    final double s = escala * (isHandSelected ? 1.1 : 1.0);

    final Matrix4 antes = Matrix4.identity()
      ..setEntry(3, 2, perspectiva)
      ..translateByDouble(0.0, isHandSelected ? -14.0 : 0.0, 0.0, 1.0)
      ..rotateX(inclinacionBase);
    final Matrix4 despues = Matrix4.diagonal3Values(s, s, s);

    return ManoTransformada(
      rotacion: rotacion,
      antes: antes,
      despues: despues,
      alignment: Alignment.bottomCenter,
      builder: (BuildContext context, bool caraVisible) => ManoVrWidget(
        cards: cards,
        isHandSelected: isHandSelected,
        isFaceUp: caraVisible,
        onPlayCard: onPlayCard,
        selectedCardId: selectedCardId,
        onSelectCard: onSelectCard,
      ),
    );
  }
}
