import 'dart:math';
import 'package:flutter/material.dart';

enum _TipoConfirmacion { uno, reversa }

/// RF-21 / RF-22: animación de confirmación en el centro de la mesa cuando se
/// canta "¡UNO!" o se confirma el cambio de sentido de una Reversa.
///
/// Se dispara al aumentar [unoCount] o [reverseCount], así funciona igual si la
/// acción vino de un gesto o de su botón táctil. No bloquea toques (IgnorePointer)
/// y solo anima transformaciones y opacidad, que son baratas (RNF-01).
class AnimacionConfirmacion extends StatefulWidget {
  const AnimacionConfirmacion({
    super.key,
    required this.unoCount,
    required this.reverseCount,
    required this.isClockwise,
  });

  final int unoCount;
  final int reverseCount;

  /// Sentido NUEVO tras la Reversa (las flechas giran hacia ese lado).
  final bool isClockwise;

  static const Duration duracion = Duration(milliseconds: 900);

  @override
  State<AnimacionConfirmacion> createState() => _AnimacionConfirmacionState();
}

class _AnimacionConfirmacionState extends State<AnimacionConfirmacion> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  _TipoConfirmacion? _tipo;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AnimacionConfirmacion.duracion)
      ..addStatusListener((AnimationStatus status) {
        if (status == AnimationStatus.completed && mounted) setState(() => _tipo = null);
      });
  }

  @override
  void didUpdateWidget(covariant AnimacionConfirmacion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reverseCount > oldWidget.reverseCount) {
      _reproducir(_TipoConfirmacion.reversa);
    } else if (widget.unoCount > oldWidget.unoCount) {
      _reproducir(_TipoConfirmacion.uno);
    }
  }

  /// Se llama desde [didUpdateWidget], justo antes de que Flutter vuelva a
  /// ejecutar build(), así que no hace falta setState.
  void _reproducir(_TipoConfirmacion tipo) {
    _tipo = tipo;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _TipoConfirmacion? tipo = _tipo;
    if (tipo == null) return const SizedBox.shrink();

    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? child) {
                final double t = _controller.value;
                // Aparece rápido, se mantiene y se desvanece en el último 30 %.
                final double opacidad = t < 0.7 ? 1.0 : (1 - (t - 0.7) / 0.3).clamp(0.0, 1.0);
                return Opacity(
                  opacity: opacidad,
                  child: tipo == _TipoConfirmacion.uno ? _uno(t) : _reversa(t),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _uno(double t) {
    final double escala = Curves.elasticOut.transform((t / 0.6).clamp(0.0, 1.0)) * 1.1 + 0.2;
    return Transform.scale(
      scale: escala,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFE63946),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.yellow, width: 4),
          boxShadow: const <BoxShadow>[BoxShadow(color: Color(0xAAFFD60A), blurRadius: 30, spreadRadius: 4)],
        ),
        child: const Text(
          '¡UNO!',
          style: TextStyle(
            color: Colors.yellow,
            fontSize: 48,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
            letterSpacing: 2,
          ),
        ),
      ),
    );
  }

  Widget _reversa(double t) {
    final double giro = Curves.easeInOutBack.transform((t / 0.7).clamp(0.0, 1.0)) * pi;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Transform.rotate(
          angle: widget.isClockwise ? giro : -giro,
          child: Container(
            width: 110,
            height: 110,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.deepPurple.withValues(alpha: 0.85),
              border: Border.all(color: Colors.amberAccent, width: 4),
              boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x887C4DFF), blurRadius: 30, spreadRadius: 4)],
            ),
            child: Icon(
              widget.isClockwise ? Icons.rotate_right : Icons.rotate_left,
              color: Colors.amberAccent,
              size: 72,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
          child: Text(
            widget.isClockwise ? 'Sentido: horario' : 'Sentido: antihorario',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ],
    );
  }
}
