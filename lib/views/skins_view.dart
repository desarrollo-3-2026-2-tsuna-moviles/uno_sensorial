import 'package:flutter/material.dart';
import '../models/skin_model.dart';
import '../viewmodels/settings_viewmodel.dart';

/// Catálogo de skins (RF-06): reverso de las cartas y tapete de la mesa.
/// La elección se guarda en el dispositivo a través del SettingsViewModel.
class SkinsView extends StatelessWidget {
  final SettingsViewModel ajustes;

  const SkinsView({super.key, required this.ajustes});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D0D1A),
        title: const Text('Skins', style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: ListenableBuilder(
        listenable: ajustes,
        builder: (BuildContext context, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              const _Titulo(texto: 'Reverso de las cartas'),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  for (final SkinReverso skin in CatalogoSkins.reversos)
                    _OpcionSkin(
                      nombre: skin.nombre,
                      seleccionado: skin.id == ajustes.reversoId,
                      onTap: () => ajustes.elegirReverso(skin.id),
                      vistaPrevia: _ReversoCarta(color: skin.color),
                    ),
                ],
              ),
              const SizedBox(height: 28),
              const _Titulo(texto: 'Tapete de la mesa'),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  for (final SkinTapete skin in CatalogoSkins.tapetes)
                    _OpcionSkin(
                      nombre: skin.nombre,
                      seleccionado: skin.id == ajustes.tapeteId,
                      onTap: () => ajustes.elegirTapete(skin.id),
                      vistaPrevia: _Tapete(colores: skin.colores),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  final String texto;

  const _Titulo({required this.texto});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        texto,
        style: const TextStyle(color: Color(0xFFF0F0F0), fontWeight: FontWeight.w900, fontSize: 17),
      ),
    );
  }
}

class _OpcionSkin extends StatelessWidget {
  final String nombre;
  final bool seleccionado;
  final VoidCallback onTap;
  final Widget vistaPrevia;

  const _OpcionSkin({
    required this.nombre,
    required this.seleccionado,
    required this.onTap,
    required this.vistaPrevia,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 100,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: seleccionado ? 0.10 : 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: seleccionado ? const Color(0xFFFFD60A) : Colors.white.withValues(alpha: 0.1),
            width: seleccionado ? 2.5 : 1,
          ),
        ),
        child: Column(
          children: <Widget>[
            SizedBox(height: 80, child: Center(child: vistaPrevia)),
            const SizedBox(height: 8),
            Text(
              nombre,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: seleccionado ? const Color(0xFFFFD60A) : const Color(0xFFF0F0F0),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (seleccionado) const Icon(Icons.check_circle, color: Color(0xFFFFD60A), size: 18),
          ],
        ),
      ),
    );
  }
}

/// Mini carta boca abajo (igual al reverso de CartaUnoWidget).
class _ReversoCarta extends StatelessWidget {
  final Color color;

  const _ReversoCarta({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 50,
      height: 76,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Center(
        child: Transform.rotate(
          angle: -0.25,
          child: Container(
            width: 40,
            height: 30,
            decoration: BoxDecoration(
              color: Colors.amber,
              borderRadius: const BorderRadius.all(Radius.elliptical(40, 30)),
              border: Border.all(color: Colors.black, width: 1.5),
            ),
            child: const Center(
              child: Text(
                'UNO',
                style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 10),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Círculo con el degradado del tapete (como se ve la mesa en la partida).
class _Tapete extends StatelessWidget {
  final List<Color> colores;

  const _Tapete({required this.colores});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: colores, stops: const <double>[0.0, 0.6, 1.0]),
        border: Border.all(color: const Color(0xFF8B5A2B), width: 5),
      ),
    );
  }
}
