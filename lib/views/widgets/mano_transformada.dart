import 'dart:math';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:vector_math/vector_math_64.dart' as vmath;

/// Aplica a una mano de cartas una rotación 3D (Matrix4) que sigue SUAVEMENTE
/// a la orientación recibida (RF-18, RF-19).
///
/// La orientación llega a ritmos distintos (sensores locales ~50 Hz, red 20 Hz),
/// pero la pantalla se dibuja a 60 FPS (RNF-01). En cada frame se interpola
/// (SLERP) desde la orientación mostrada hacia la última recibida, así la mano
/// no va "a saltos". Cuando alcanza el objetivo, el ticker se detiene para no
/// gastar batería.
///
/// Matriz final = [antes] · R(orientación suavizada) · [despues].
class ManoTransformada extends StatefulWidget {
  const ManoTransformada({
    super.key,
    required this.rotacion,
    required this.builder,
    this.antes,
    this.despues,
    this.velocidad = 18.0,
    this.alignment = Alignment.center,
  });

  /// Orientación objetivo (sensor local o vector remoto).
  final vmath.Quaternion rotacion;

  /// Construye la mano; `caraVisible` es false cuando la mano muestra su reverso.
  final Widget Function(BuildContext context, bool caraVisible) builder;

  /// Transformación previa a la rotación (perspectiva, inclinación base, desplazamiento).
  final Matrix4? antes;

  /// Transformación posterior a la rotación (por ejemplo, escala).
  final Matrix4? despues;

  /// Rapidez del suavizado (1/s). Más alto = sigue antes al objetivo.
  /// Con 18, en ~55 ms recorre el 63 % del camino: respuesta < 100 ms (RNF-02).
  final double velocidad;

  final Alignment alignment;

  @override
  State<ManoTransformada> createState() => _ManoTransformadaState();
}

class _ManoTransformadaState extends State<ManoTransformada> with SingleTickerProviderStateMixin {
  late vmath.Quaternion _mostrada;
  late final Ticker _ticker;
  Duration _ultimoTick = Duration.zero;

  /// Por debajo de este ángulo (rad) se considera que ya llegó al objetivo.
  static const double _umbralLlegada = 0.002;

  @override
  void initState() {
    super.initState();
    _mostrada = widget.rotacion.normalized();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(covariant ManoTransformada oldWidget) {
    super.didUpdateWidget(oldWidget);
    final vmath.Quaternion objetivo = widget.rotacion.normalized();
    if (_anguloEntre(_mostrada, objetivo) > _umbralLlegada && !_ticker.isActive) {
      _ultimoTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final double dt = ((elapsed - _ultimoTick).inMicroseconds / 1e6).clamp(0.0, 0.1);
    _ultimoTick = elapsed;

    final vmath.Quaternion objetivo = widget.rotacion.normalized();
    // Suavizado exponencial independiente de los FPS.
    final double alpha = 1 - exp(-widget.velocidad * dt);

    setState(() {
      _mostrada = slerpCuaterniones(_mostrada, objetivo, alpha);
      if (_anguloEntre(_mostrada, objetivo) <= _umbralLlegada) {
        _mostrada = objetivo;
        _ticker.stop();
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Matrix4 matriz = (widget.antes?.clone() ?? Matrix4.identity())
      ..multiply(vmath.Matrix4.compose(vmath.Vector3.zero(), _mostrada, vmath.Vector3(1, 1, 1)));
    if (widget.despues != null) matriz.multiply(widget.despues!);

    // Cara visible si la normal de la mano no apunta hacia atrás.
    final bool caraVisible = _mostrada.rotated(vmath.Vector3(0, 0, 1)).z >= 0;

    // RepaintBoundary dentro de Transform: aísla el repintado (RNF-01) sin
    // recortar el hit-test a la caja previa a la transformación 3D.
    return Transform(
      transform: matriz,
      alignment: widget.alignment,
      child: RepaintBoundary(
        child: widget.builder(context, caraVisible),
      ),
    );
  }
}

/// Ángulo (rad) de la rotación que separa dos cuaterniones.
double _anguloEntre(vmath.Quaternion a, vmath.Quaternion b) {
  final double dot = (a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w).abs().clamp(0.0, 1.0);
  return 2 * acos(dot);
}

/// Interpolación esférica (SLERP) entre dos orientaciones, por el camino corto.
vmath.Quaternion slerpCuaterniones(vmath.Quaternion a, vmath.Quaternion b, double t) {
  double dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
  vmath.Quaternion destino = b;
  if (dot < 0) {
    dot = -dot;
    destino = vmath.Quaternion(-b.x, -b.y, -b.z, -b.w);
  }

  if (dot > 0.9995) {
    final vmath.Quaternion lineal = vmath.Quaternion(
      a.x + t * (destino.x - a.x),
      a.y + t * (destino.y - a.y),
      a.z + t * (destino.z - a.z),
      a.w + t * (destino.w - a.w),
    )..normalize();
    return lineal;
  }

  final double theta0 = acos(dot);
  final double theta = theta0 * t;
  final double s0 = cos(theta) - dot * sin(theta) / sin(theta0);
  final double s1 = sin(theta) / sin(theta0);
  return vmath.Quaternion(
    s0 * a.x + s1 * destino.x,
    s0 * a.y + s1 * destino.y,
    s0 * a.z + s1 * destino.z,
    s0 * a.w + s1 * destino.w,
  )..normalize();
}
