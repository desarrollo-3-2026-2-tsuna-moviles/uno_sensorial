import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;
import '../../models/card_model.dart';
import '../../models/player_model.dart';
import '../vr/pseudo_view.dart';
import '../vr/vr_room_painter.dart';
import 'carta_uno_widget.dart';
import 'mano_local_widget.dart';
import 'mano_remota_widget.dart';
import 'table_geometry.dart';
import 'vr_player_widgets.dart';

/// Escena en primera persona: sala y mesa de fondo, rivales repartidos a partes
/// iguales alrededor de la mesa y, delante del jugador, su mano de cartas.
///
/// - `yaw`/`pitch`: giro de la cabeza (solo con la mano sin seleccionar).
/// - `handRotation`: giro libre de la mano local (RF-18).
/// - `remoteOrientations`: orientación de cada rival por id, recibida por red (RF-19).
class VrTableScene extends StatelessWidget {
  const VrTableScene({
    super.key,
    required this.players,
    required this.currentTurnSeatIndex,
    required this.topCard,
    required this.rotationController,
    required this.yaw,
    required this.pitch,
    required this.handRotation,
    required this.isHandSelected,
    required this.onPlayCard,
    this.onDrawCard,
    this.remoteOrientations = const <String, vmath.Quaternion>{},
    this.remoteRevealedHands = const <String, List<UnoCard>>{},
    this.selectedCardId,
    this.onSelectCard,
    this.isClockwise = true,
  });

  /// Jugadores en orden de asiento: el primero es el jugador local.
  final List<PlayerModel> players;
  final int currentTurnSeatIndex;
  final UnoCard? topCard;
  final AnimationController rotationController;
  final double yaw;
  final double pitch;
  final vmath.Quaternion handRotation;
  final bool isHandSelected;
  final void Function(UnoCard card) onPlayCard;
  final VoidCallback? onDrawCard;

  /// RF-19: orientación de cada rival (por id de jugador).
  final Map<String, vmath.Quaternion> remoteOrientations;

  /// Cartas reveladas por cada rival al voltear su teléfono hacia la mesa.
  final Map<String, List<UnoCard>> remoteRevealedHands;

  /// Selección controlada por el ViewModel (para "Lanzar Carta" y el gesto).
  final String? selectedCardId;
  final void Function(UnoCard card)? onSelectCard;

  /// Sentido de juego (el indicador del centro gira hacia ese lado).
  final bool isClockwise;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints constraints) {
      final Size size = constraints.biggest;
      final int n = players.isEmpty ? 1 : players.length;
      final double radius = TableGeometry.tableRadius(n);
      final PseudoView view = PseudoView(
        size: size,
        yaw: PseudoView.clampYaw(yaw),
        pitch: PseudoView.clampPitch(pitch),
        tableRadius: radius,
      );

      final int turnSeat = players.indexWhere((PlayerModel p) => p.seatIndex == currentTurnSeatIndex);

      // Rivales (fan + placa): se dibujan de lejos a cerca
      final List<({double forward, Widget widget})> standing = <({double forward, Widget widget})>[];
      for (int k = 1; k < players.length; k++) {
        final Offset dir = TableGeometry.seatPosition(k, n, 1.0);
        final PlayerModel player = players[k];
        final bool isTurn = k == turnSeat;

        final ScenePoint fan = view.project(dir.dx * (radius - 34), dir.dy * (radius - 34), 6);
        if (fan.visible) {
          standing.add((
            forward: fan.forward,
            widget: _anchored(
              view,
              fan,
              1.0,
              ManoRemotaWidget.size,
              // RF-19: la mano del rival refleja la orientación de su teléfono.
              ManoRemotaWidget(
                cardCount: player.cardCount,
                rotacion: remoteOrientations[player.id] ?? vmath.Quaternion.identity(),
                revealedCards: remoteRevealedHands[player.id] ?? const <UnoCard>[],
              ),
            ),
          ));
        }

        final ScenePoint plate = view.project(dir.dx * (radius + 58), dir.dy * (radius + 58), 62);
        if (plate.visible) {
          standing.add((
            forward: plate.forward + 1,
            widget: _anchored(
              view,
              plate,
              1.15,
              PlayerNameplate.size,
              PlayerNameplate(player: player, isCurrentTurn: isTurn),
            ),
          ));
        }
      }
      standing.sort((a, b) => b.forward.compareTo(a.forward));

      final ScenePoint center = view.project(0, 0);
      final double squash = (view.eyeHeight / center.forward).clamp(0.25, 1.0);
      final double centerScale = view.screenScale(center.forward, 1.25);

      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          CustomPaint(painter: VrRoomPainter(view: view, seatCount: n, turnSeat: turnSeat)),

          // Mazo, sentido de giro y descarte sobre el fieltro
          if (center.visible)
            Positioned(
              left: center.x,
              top: center.y,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: Transform(
                  transform: vmath.Matrix4.diagonal3Values(centerScale, centerScale * squash, 1),
                  alignment: Alignment.center,
                  child: _TableCenterPiece(
                    topCard: topCard,
                    rotationController: rotationController,
                    onDrawCard: onDrawCard,
                    isClockwise: isClockwise,
                  ),
                ),
              ),
            ),

          for (final ({double forward, Widget widget}) item in standing) item.widget,

          // RF-18: mano local, delante del jugador, con inclinación/rotación suavizada.
          Positioned(
            left: 0,
            right: 0,
            bottom: 6 * view.ui,
            child: Center(
              child: ManoLocalWidget(
                cards: players.isEmpty ? const <UnoCard>[] : players.first.cards,
                rotacion: handRotation,
                escala: view.ui,
                isHandSelected: isHandSelected,
                onPlayCard: onPlayCard,
                selectedCardId: selectedCardId,
                onSelectCard: onSelectCard,
              ),
            ),
          ),
        ],
      );
    });
  }

  /// Coloca un widget de pie con su base en el punto proyectado, escalado por distancia.
  Widget _anchored(PseudoView view, ScenePoint p, double worldScale, Size size, Widget child) {
    final double s = view.screenScale(p.forward, worldScale);
    final double dim = (0.55 + 0.45 * (view.viewerDistance / p.forward).clamp(0.0, 1.0)).clamp(0.55, 1.0);
    return Positioned(
      left: p.x,
      top: p.y,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -1.0),
        child: Opacity(
          opacity: dim,
          child: Transform.scale(
            scale: s,
            alignment: Alignment.bottomCenter,
            child: SizedBox.fromSize(size: size, child: child),
          ),
        ),
      ),
    );
  }
}

class _TableCenterPiece extends StatelessWidget {
  const _TableCenterPiece({
    required this.topCard,
    required this.rotationController,
    this.onDrawCard,
    this.isClockwise = true,
  });

  final UnoCard? topCard;
  final AnimationController rotationController;
  final VoidCallback? onDrawCard;
  final bool isClockwise;

  static const double _w = 58;
  static const double _h = 86;

  Widget _label(String text) => Text(
        text,
        style: const TextStyle(color: Colors.amberAccent, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.2),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GestureDetector(
          onTap: onDrawCard,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _label('MAZO'),
              const SizedBox(height: 4),
              // ignore: prefer_const_constructors
              CartaUnoWidget(
                card: const UnoCard(id: 'deck', color: UnoColor.red, type: UnoType.number),
                isFaceUp: false,
                width: _w,
                height: _h,
              ),
            ],
          ),
        ),
        const SizedBox(width: 18),
        // RF-12 / RF-21: el indicador gira en el sentido de juego actual.
        RotationTransition(
          turns: isClockwise ? rotationController : ReverseAnimation(rotationController),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.45),
              border: Border.all(color: Colors.amber, width: 2),
            ),
            child: Transform.flip(
              flipX: !isClockwise,
              child: const Icon(Icons.sync, color: Colors.amberAccent, size: 26),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _label('DESCARTE'),
            const SizedBox(height: 4),
            if (topCard != null)
              CartaUnoWidget(card: topCard!, isFaceUp: true, width: _w, height: _h)
            else
              Container(
                width: _w,
                height: _h,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white24, width: 1.5),
                ),
                child: const Center(child: Text('VACÍO', style: TextStyle(color: Colors.white38, fontSize: 10))),
              ),
          ],
        ),
      ],
    );
  }
}
