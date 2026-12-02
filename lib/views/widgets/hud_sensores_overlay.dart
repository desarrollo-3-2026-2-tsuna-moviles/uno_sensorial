import 'dart:async';
import 'package:flutter/material.dart';

/// HUD de sensores que va SOBRE la mesa (MesaView / `Game3DTableView`).
///
/// - RF-23 / RNF-06: botón de Calibración Rápida siempre visible, a un toque.
///   Al pulsarlo da feedback inmediato (anillo de luz + toast) en menos de 1 s,
///   sin pausar ni bloquear la mesa.
/// - RF-24: botones táctiles alternativos a los gestos: "Lanzar Carta" y "¡UNO!",
///   y "Cambiar sentido" cuando hay una Reversa pendiente.
///
/// Solo ocupa sus botones: el resto de la pantalla sigue recibiendo toques.
class HudSensoresOverlay extends StatefulWidget {
  const HudSensoresOverlay({
    super.key,
    required this.onCalibrar,
    required this.onLanzarCarta,
    required this.onUno,
    this.onRobar,
    this.puedeLanzar = false,
    this.puedeCantarUno = false,
    this.puedeRobar = true,
    this.esperandoReversa = false,
    this.onConfirmarReversa,
  });

  final VoidCallback onCalibrar;
  final VoidCallback onLanzarCarta;
  final VoidCallback onUno;
  final VoidCallback? onRobar;

  /// Hay una carta seleccionada (si no, "Lanzar Carta" se ve desactivado).
  final bool puedeLanzar;

  /// Las cartas permiten cantar UNO (el botón se resalta).
  final bool puedeCantarUno;

  /// Si el jugador local puede robar del mazo en su turno (RF-13).
  final bool puedeRobar;

  /// RF-21: hay una Reversa esperando confirmación.
  final bool esperandoReversa;
  final VoidCallback? onConfirmarReversa;

  /// Duración del feedback de calibración (< 1 s, RF-23).
  static const Duration duracionFeedback = Duration(milliseconds: 700);

  @override
  State<HudSensoresOverlay> createState() => _HudSensoresOverlayState();
}

class _HudSensoresOverlayState extends State<HudSensoresOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _glow;
  Timer? _toastTimer;
  bool _mostrarToast = false;

  @override
  void initState() {
    super.initState();
    _glow = AnimationController(vsync: this, duration: HudSensoresOverlay.duracionFeedback);
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _glow.dispose();
    super.dispose();
  }

  void _calibrar() {
    // Primero la acción (instantánea) y luego el feedback: respuesta < 100 ms (RNF-02).
    widget.onCalibrar();
    _glow.forward(from: 0);
    _toastTimer?.cancel();
    setState(() => _mostrarToast = true);
    _toastTimer = Timer(HudSensoresOverlay.duracionFeedback, () {
      if (mounted) setState(() => _mostrarToast = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Stack(
            children: <Widget>[
              // RF-21 / RF-24: aviso de Reversa con su botón táctil equivalente.
              if (widget.esperandoReversa)
                Positioned(
                  top: 56,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _AvisoReversa(onConfirmar: widget.onConfirmarReversa),
                  ),
                ),

              // RF-23 / RNF-06: calibración rápida, siempre visible a la derecha.
              Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _mostrarToast ? 1 : 0,
                        duration: const Duration(milliseconds: 120),
                        child: const _ToastCalibrado(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _BotonCalibrar(glow: _glow, confirmado: _mostrarToast, onPressed: _calibrar),
                  ],
                ),
              ),

              // RF-24: alternativas táctiles a los gestos de lanzar y cantar UNO (y robar RF-13).
              Align(
                alignment: Alignment.bottomRight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    _BotonHud(
                      etiqueta: '¡UNO!',
                      icono: Icons.campaign,
                      color: widget.puedeCantarUno ? const Color(0xFFE63946) : const Color(0xFF7A1F27),
                      colorTexto: Colors.yellow,
                      onPressed: widget.onUno,
                    ),
                    if (widget.onRobar != null) ...<Widget>[
                      const SizedBox(height: 8),
                      _BotonHud(
                        etiqueta: 'Robar',
                        icono: Icons.add_card,
                        color: const Color(0xFF2E7D32),
                        colorTexto: Colors.white,
                        onPressed: widget.puedeRobar ? widget.onRobar : null,
                      ),
                    ],
                    const SizedBox(height: 8),
                    _BotonHud(
                      etiqueta: 'Lanzar Carta',
                      icono: Icons.send,
                      color: const Color(0xFF1565C0),
                      colorTexto: Colors.white,
                      onPressed: widget.puedeLanzar ? widget.onLanzarCarta : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botón circular de calibración (56 dp) con un anillo de luz que se expande al pulsarlo.
class _BotonCalibrar extends StatelessWidget {
  const _BotonCalibrar({required this.glow, required this.confirmado, required this.onPressed});

  final Animation<double> glow;
  final bool confirmado;
  final VoidCallback onPressed;

  static const double _tamano = 56;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _tamano,
      height: _tamano,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          // Glow animado: anillo que crece y se desvanece.
          IgnorePointer(
            child: AnimatedBuilder(
              animation: glow,
              builder: (BuildContext context, Widget? child) {
                final double t = glow.value;
                if (t == 0 || t == 1) return const SizedBox.shrink();
                return Transform.scale(
                  scale: 1 + t * 0.9,
                  child: Container(
                    width: _tamano,
                    height: _tamano,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.greenAccent.withValues(alpha: 1 - t), width: 3),
                      boxShadow: <BoxShadow>[
                        BoxShadow(color: Colors.greenAccent.withValues(alpha: 0.6 * (1 - t)), blurRadius: 18),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Semantics(
            button: true,
            label: 'Calibrar sensores',
            child: Tooltip(
              message: 'Calibrar: tomar la posición actual como cero',
              child: Material(
                shape: const CircleBorder(),
                color: confirmado ? Colors.green : const Color(0xFF1E88E5),
                elevation: 6,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onPressed,
                  child: SizedBox(
                    width: _tamano,
                    height: _tamano,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 120),
                      child: Icon(
                        confirmado ? Icons.check : Icons.center_focus_strong,
                        key: ValueKey<bool>(confirmado),
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToastCalibrado extends StatelessWidget {
  const _ToastCalibrado();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.greenAccent),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.check_circle, color: Colors.greenAccent, size: 16),
          SizedBox(width: 6),
          Text('Calibrado', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Botón del HUD con área táctil de al menos 48 dp.
class _BotonHud extends StatelessWidget {
  const _BotonHud({
    required this.etiqueta,
    required this.icono,
    required this.color,
    required this.colorTexto,
    required this.onPressed,
  });

  final String etiqueta;
  final IconData icono;
  final Color color;
  final Color colorTexto;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final double paddingHorizontal = MediaQuery.sizeOf(context).width < 720 ? 10 : 14;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icono, size: 18),
        label: Text(etiqueta, style: const TextStyle(fontWeight: FontWeight.w900)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: colorTexto,
          disabledBackgroundColor: Colors.black54,
          disabledForegroundColor: Colors.white38,
          padding: EdgeInsets.symmetric(horizontal: paddingHorizontal, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}

class _AvisoReversa extends StatelessWidget {
  const _AvisoReversa({required this.onConfirmar});

  final VoidCallback? onConfirmar;

  @override
  Widget build(BuildContext context) {
    // Ancho máximo para que el aviso no tape la mesa ni se desborde en pantallas pequeñas.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Material(
        color: Colors.deepPurple.shade700,
        borderRadius: BorderRadius.circular(14),
        elevation: 6,
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 4, top: 4, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.screen_rotation, color: Colors.white),
              const SizedBox(width: 10),
              // Flexible: si no cabe, el texto salta de línea en vez de desbordarse.
              const Flexible(
                child: Text(
                  'Gira el teléfono para cambiar el sentido',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: onConfirmar,
                style: TextButton.styleFrom(foregroundColor: Colors.amberAccent, minimumSize: const Size(48, 48)),
                child: const Text('Cambiar sentido'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
