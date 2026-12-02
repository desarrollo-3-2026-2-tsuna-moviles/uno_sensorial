import 'package:flutter/foundation.dart';
import '../models/card_model.dart';

/// Acciones que el jugador local puede hacer en la mesa, ya sea con un gesto
/// (RF-20 a RF-22) o con su botón táctil equivalente (RF-24).
///
/// La implementan los ViewModels de las dos mesas ([GameViewModel] y
/// [Game3DViewModel]), así los gestos, los botones del HUD y las animaciones
/// funcionan igual en ambas sin duplicar código.
abstract interface class AccionesJuegoLocal implements Listenable {
  /// Carta seleccionada para lanzar (RF-20), o `null`.
  UnoCard? get selectedCard;

  /// Juega la carta seleccionada aplicando la validación de RF-10.
  bool playSelectedCard();

  /// RF-21: tras jugar una Reversa, se espera un giro (o el botón) para confirmarla.
  bool get isAwaitingReverseConfirmation;

  /// RF-21: confirma el cambio de sentido.
  bool confirmReverse();

  /// Sentido de juego actual (para la animación de cambio de sentido).
  bool get isClockwise;

  /// Aumenta con cada cambio de sentido confirmado (dispara la animación, RF-21).
  int get reverseCount;

  /// RF-22: si las cartas permiten cantar "¡UNO!" ahora mismo.
  bool get canCallUno;

  /// RF-22: canta "¡UNO!".
  bool callUno();

  /// Aumenta cada vez que se canta "¡UNO!" con éxito (dispara la animación, RF-22).
  int get unoCount;
}

/// RF-10: una carta se puede jugar si coincide en color, número o símbolo
/// con la carta superior, o si es comodín.
///
/// Simplificación: aún no hay selector de color para comodines, así que
/// sobre un comodín se acepta cualquier carta.
bool esJugadaValida(UnoCard card, UnoCard? top) {
  if (top == null) return true;
  if (card.color == UnoColor.wild) return true;
  if (top.color == UnoColor.wild) return true;
  if (card.color == top.color) return true;
  if (card.type == UnoType.number && top.type == UnoType.number && card.number == top.number) return true;
  if (card.type != UnoType.number && card.type == top.type) return true;
  return false;
}
