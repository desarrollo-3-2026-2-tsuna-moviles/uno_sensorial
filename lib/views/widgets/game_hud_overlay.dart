import 'package:flutter/material.dart';
import '../../models/card_model.dart';
import '../../viewmodels/game_3d_viewmodel.dart';

/// Superposición de Interfaz de Usuario (HUD de Botones e Información) sobre el escenario 3D.
/// Muestra el turno actual, el sentido de juego, el color activo y el mazo (RF-12).
class GameHudOverlay extends StatelessWidget {
  final Game3DViewModel game3DViewModel;
  final VoidCallback onExit;
  final VoidCallback? onResetMouseRotation;

  const GameHudOverlay({
    super.key,
    required this.game3DViewModel,
    required this.onExit,
    this.onResetMouseRotation,
  });

  Color _colorFor(UnoColor color) {
    switch (color) {
      case UnoColor.red:
        return const Color(0xFFD32F2F);
      case UnoColor.blue:
        return const Color(0xFF0055B8);
      case UnoColor.green:
        return const Color(0xFF2E7D32);
      case UnoColor.yellow:
        return const Color(0xFFFBC02D);
      case UnoColor.wild:
        return Colors.white;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool myTurn = game3DViewModel.isLocalPlayerTurn;
    final String turnLabel = game3DViewModel.isGameOver
        ? 'Fin de partida'
        : (myTurn ? 'Tu turno' : 'Turno: ${game3DViewModel.currentPlayer?.name ?? '...'}');

    return Positioned.fill(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: <Widget>[
              // Barra Superior (Botón Salir + Estado + Indicadores RF-12)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        child: InkWell(
                          onTap: onExit,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.black87,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Row(
                              children: <Widget>[
                                Icon(Icons.arrow_back, color: Colors.white, size: 18),
                                SizedBox(width: 6),
                                Text('Menú', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (onResetMouseRotation != null) ...<Widget>[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          child: InkWell(
                            onTap: onResetMouseRotation,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.blueGrey.shade900,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.6)),
                              ),
                              child: const Row(
                                children: <Widget>[
                                  Icon(Icons.mouse, color: Colors.cyanAccent, size: 16),
                                  SizedBox(width: 4),
                                  Text('Reset', style: TextStyle(color: Colors.cyanAccent, fontWeight: FontWeight.bold, fontSize: 11)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Mensaje de Estado e Indicador de Modo
                  Flexible(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.amber, width: 1.5),
                      ),
                      child: Text(
                        game3DViewModel.statusMessage,
                        style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 12),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ),

                  // RF-12: Turno actual, sentido de juego, color activo y cartas en mazo
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: myTurn ? Colors.greenAccent : Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _colorFor(game3DViewModel.activeColor),
                            border: Border.all(color: Colors.white, width: 1.2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          game3DViewModel.isClockwise ? Icons.rotate_right : Icons.rotate_left,
                          color: Colors.lightBlueAccent,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: Text(
                            turnLabel,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                              color: myTurn ? Colors.greenAccent : Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Mazo: ${game3DViewModel.deckCount}',
                          style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // RF-13: botón para atrapar a un rival que olvidó cantar UNO
              if (game3DViewModel.canCatchOpponentUno)
                Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                      child: ElevatedButton.icon(
                        onPressed: game3DViewModel.catchOpponentUno,
                        icon: const Icon(Icons.warning_amber_rounded, size: 18),
                        label: const Text('¡Atrapar UNO! (+2)'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFD32F2F),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
