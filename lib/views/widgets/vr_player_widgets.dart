import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/card_model.dart';
import '../../models/player_model.dart';
import 'carta_uno_widget.dart';

/// Placa de un rival: avatar y nombre.
class PlayerNameplate extends StatelessWidget {
  const PlayerNameplate({super.key, required this.player, required this.isCurrentTurn});

  static const Size size = Size(128, 44);

  final PlayerModel player;
  final bool isCurrentTurn;

  @override
  Widget build(BuildContext context) {
    final Color accent = isCurrentTurn ? Colors.amberAccent : Colors.white24;
    return Container(
      width: size.width,
      height: size.height,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent, width: isCurrentTurn ? 2.5 : 1),
        boxShadow: isCurrentTurn
            ? const <BoxShadow>[BoxShadow(color: Color(0x80FFD60A), blurRadius: 14, spreadRadius: 2)]
            : null,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 12,
                backgroundColor: isCurrentTurn ? Colors.amberAccent : Colors.blueAccent,
                child: Text(
                  player.name.isEmpty ? '?' : player.name[0].toUpperCase(),
                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  player.isBot ? '${player.name} 🤖' : player.name, // RF-31
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: player.cardCount == 1
                      ? const Color(0xFFE63946)
                      : Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${player.cardCount}',
                  style: TextStyle(
                    color: player.cardCount == 1 ? Colors.white : const Color(0xFFFFD60A),
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Abanico de cartas que un rival sostiene frente a sí (boca abajo por defecto,
/// o boca arriba cuando el rival gira su teléfono para mostrarlas).
class OpponentHandFan extends StatelessWidget {
  const OpponentHandFan({
    super.key,
    required this.cardCount,
    this.revealedCards = const <UnoCard>[],
    this.isFaceUp = false,
  });

  static const Size size = Size(130, 92);
  static const int maxVisible = 20;

  final int cardCount;
  final List<UnoCard> revealedCards;
  final bool isFaceUp;

  @override
  Widget build(BuildContext context) {
    final bool mostrarFrente = isFaceUp && revealedCards.isNotEmpty;
    final int totalCount = mostrarFrente ? revealedCards.length : cardCount;
    final int count = min(totalCount, maxVisible);
    final double step = count <= 1 ? 0 : min(0.14, 1.3 / (count - 1));
    return SizedBox.fromSize(
      size: size,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: <Widget>[
          for (int i = 0; i < count; i++)
            Transform.rotate(
              angle: (i - (count - 1) / 2) * step,
              alignment: const Alignment(0, 2.4),
              child: CartaUnoWidget(
                card: mostrarFrente
                    ? revealedCards[i]
                    : const UnoCard(id: 'back', color: UnoColor.red, type: UnoType.number),
                isFaceUp: mostrarFrente,
                width: 48,
                height: 72,
              ),
            ),
          if (totalCount > maxVisible)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFD60A)),
                ),
                child: Text(
                  '+${totalCount - maxVisible}',
                  style: const TextStyle(
                    color: Color(0xFFFFD60A),
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
