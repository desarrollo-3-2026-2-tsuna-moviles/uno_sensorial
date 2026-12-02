import 'package:vector_math/vector_math_64.dart' as vmath;
import 'card_model.dart';

/// Modelo de Jugador en la arquitectura MVVM
class PlayerModel {
  final String id;
  final String name;
  final int seatIndex;
  final List<UnoCard> cards;
  final bool isReady;
  vmath.Quaternion rotation;

  /// RF-31: el jugador se desconectó y ahora juega un bot en su lugar.
  final bool isBot;

  PlayerModel({
    required this.id,
    required this.name,
    required this.seatIndex,
    List<UnoCard>? cards,
    this.isReady = false,
    vmath.Quaternion? rotation,
    this.isBot = false,
  })  : cards = cards ?? <UnoCard>[],
        rotation = rotation ?? vmath.Quaternion.identity();

  int get cardCount => cards.length;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'seatIndex': seatIndex,
        'cardCount': cards.length,
        'isReady': isReady,
        'isBot': isBot,
      };

  factory PlayerModel.fromJson(Map<String, dynamic> json) {
    return PlayerModel(
      id: json['id'] as String,
      name: json['name'] as String,
      seatIndex: json['seatIndex'] as int,
      isReady: json['isReady'] as bool? ?? false,
      isBot: json['isBot'] == true,
    );
  }
}
