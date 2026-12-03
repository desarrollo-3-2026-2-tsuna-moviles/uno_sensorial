import 'dart:math';
import 'package:flutter/material.dart';

/// Diseño común de Login, Registro y Recuperar contraseña:
/// fondo degradado, cartas flotantes, logo UNO y tarjeta central.
class AuthLayout extends StatelessWidget {
  final String subtitulo;
  final List<Widget> children;

  const AuthLayout({super.key, required this.subtitulo, required this.children});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[Color(0xFF0D0D1A), Color(0xFF1A0A2E), Color(0xFF0D1A2E)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            const RepaintBoundary(child: _FloatingCardsBackground()),
            SafeArea(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 400),
                            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
                            decoration: BoxDecoration(
                              color: const Color(0xF116163A),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                              boxShadow: const <BoxShadow>[
                                BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 20)),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                const Center(child: _LogoUno()),
                                const SizedBox(height: 10),
                                Text(
                                  subtitulo,
                                  style: const TextStyle(color: Color(0xFF7A7AAA), fontSize: 14),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 24),
                                ...children,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Estilo de los campos de texto de las pantallas de autenticación.
InputDecoration decoracionCampo(String texto, IconData icono, {String? error, Widget? sufijo}) {
  return InputDecoration(
    hintText: texto,
    hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
    prefixIcon: Icon(icono, color: const Color(0xFF7A7AAA), size: 20),
    suffixIcon: sufijo,
    errorText: error,
    filled: true,
    fillColor: Colors.white.withValues(alpha: 0.07),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Color(0xFFE63946), width: 1.5),
    ),
  );
}

/// Caja roja con el mensaje de error (por ejemplo "Correo o contraseña incorrectos").
class CajaError extends StatelessWidget {
  final String mensaje;

  const CajaError({super.key, required this.mensaje});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFE63946).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE63946).withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.error_outline, color: Color(0xFFE63946), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(mensaje, style: const TextStyle(color: Color(0xFFF0F0F0), fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

/// Botón principal rojo que muestra un circulito de carga mientras espera.
class BotonPrincipal extends StatelessWidget {
  final String texto;
  final bool cargando;
  final VoidCallback onPressed;

  const BotonPrincipal({
    super.key,
    required this.texto,
    required this.cargando,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: cargando ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFE63946),
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFE63946).withValues(alpha: 0.5),
        minimumSize: const Size(double.infinity, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 6,
      ),
      child: cargando
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
            )
          : Text(texto, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
    );
  }
}

class _LogoUno extends StatelessWidget {
  const _LogoUno();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFFE63946), Color(0xFFC41E3A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x80E63946), blurRadius: 20, offset: Offset(0, 6)),
        ],
      ),
      child: const Text(
        'UNO',
        style: TextStyle(
          color: Color(0xFFFFD60A),
          fontWeight: FontWeight.w900,
          fontSize: 44,
          letterSpacing: 4,
          shadows: <Shadow>[Shadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3))],
        ),
      ),
    );
  }
}

/// Cartas traslúcidas de fondo (las mismas que tenía la pantalla de login).
class _FloatingCardsBackground extends StatelessWidget {
  const _FloatingCardsBackground();

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> cards = <Map<String, dynamic>>[
      <String, dynamic>{'color': const Color(0xFFE63946), 'rot': -0.26, 'x': -0.38, 'y': -0.35, 'label': '7'},
      <String, dynamic>{'color': const Color(0xFFFFD60A), 'rot': 0.35, 'x': 0.38, 'y': -0.40, 'label': '+2'},
      <String, dynamic>{'color': const Color(0xFF2EC4B6), 'rot': -0.14, 'x': -0.40, 'y': 0.35, 'label': '↺'},
      <String, dynamic>{'color': const Color(0xFF4CC9F0), 'rot': 0.24, 'x': 0.40, 'y': 0.32, 'label': '⊘'},
      <String, dynamic>{'color': const Color(0xFFE63946), 'rot': 0.52, 'x': 0.32, 'y': -0.05, 'label': '3'},
      <String, dynamic>{'color': const Color(0xFF2EC4B6), 'rot': -0.35, 'x': -0.32, 'y': -0.02, 'label': '5'},
    ];

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double w = constraints.maxWidth;
        final double h = constraints.maxHeight;

        return Stack(
          children: cards.map((Map<String, dynamic> c) {
            final double cx = (w / 2) + (c['x'] as double) * w;
            final double cy = (h / 2) + (c['y'] as double) * h;
            final Color baseColor = c['color'] as Color;

            return Positioned(
              left: cx.clamp(0.0, max(0.0, w - 52)),
              top: cy.clamp(0.0, max(0.0, h - 78)),
              child: Transform.rotate(
                angle: c['rot'] as double,
                child: Container(
                  width: 52,
                  height: 78,
                  decoration: BoxDecoration(
                    color: baseColor.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.15), width: 2),
                  ),
                  child: Center(
                    child: Text(
                      c['label'] as String,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
