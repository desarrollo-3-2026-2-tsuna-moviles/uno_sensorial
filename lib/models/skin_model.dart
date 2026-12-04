import 'package:flutter/material.dart';

/// Reverso de las cartas (RF-06).
class SkinReverso {
  final String id;
  final String nombre;
  final Color color;

  const SkinReverso({required this.id, required this.nombre, required this.color});
}

/// Tapete de la mesa (RF-06). Son 3 colores: centro, medio y borde.
class SkinTapete {
  final String id;
  final String nombre;
  final List<Color> colores;

  const SkinTapete({required this.id, required this.nombre, required this.colores});
}

/// Catálogo de skins disponibles y skin que se está usando ahora.
class CatalogoSkins {
  static const List<SkinReverso> reversos = <SkinReverso>[
    SkinReverso(id: 'clasico', nombre: 'Clásico rojo', color: Color(0xFFB71C1C)),
    SkinReverso(id: 'azul', nombre: 'Azul noche', color: Color(0xFF0D47A1)),
    SkinReverso(id: 'morado', nombre: 'Morado', color: Color(0xFF4A148C)),
    SkinReverso(id: 'esmeralda', nombre: 'Esmeralda', color: Color(0xFF1B5E20)),
    SkinReverso(id: 'negro', nombre: 'Negro mate', color: Color(0xFF212121)),
    SkinReverso(id: 'dorado', nombre: 'Dorado', color: Color(0xFFB8860B)),
  ];

  static const List<SkinTapete> tapetes = <SkinTapete>[
    SkinTapete(
      id: 'verde',
      nombre: 'Verde casino',
      colores: <Color>[Color(0xFF2E8B3A), Color(0xFF1B5E20), Color(0xFF0B300E)],
    ),
    SkinTapete(
      id: 'azul',
      nombre: 'Azul océano',
      colores: <Color>[Color(0xFF1E88E5), Color(0xFF0D47A1), Color(0xFF051E3E)],
    ),
    SkinTapete(
      id: 'rojo',
      nombre: 'Rojo vino',
      colores: <Color>[Color(0xFFC62828), Color(0xFF8E0000), Color(0xFF3E0000)],
    ),
    SkinTapete(
      id: 'morado',
      nombre: 'Morado neón',
      colores: <Color>[Color(0xFF8E24AA), Color(0xFF4A148C), Color(0xFF1A0033)],
    ),
    SkinTapete(
      id: 'grafito',
      nombre: 'Grafito',
      colores: <Color>[Color(0xFF616161), Color(0xFF383838), Color(0xFF121212)],
    ),
  ];

  /// Skins en uso. Las lee el reverso de las cartas y el dibujo de la mesa.
  static SkinReverso reversoActual = reversos[0];
  static SkinTapete tapeteActual = tapetes[0];

  static SkinReverso buscarReverso(String id) {
    for (final SkinReverso skin in reversos) {
      if (skin.id == id) return skin;
    }
    return reversos[0];
  }

  static SkinTapete buscarTapete(String id) {
    for (final SkinTapete skin in tapetes) {
      if (skin.id == id) return skin;
    }
    return tapetes[0];
  }
}
