import 'package:flutter/material.dart';
import '../services/stats_service.dart';

/// Pantalla de Estadísticas (RF-05).
/// Muestra lo que está guardado en el dispositivo para el usuario actual.
class EstadisticasView extends StatelessWidget {
  final String userName;
  final String idEstadisticas;
  final StatsService statsService;
  final VoidCallback onBack;

  const EstadisticasView({
    super.key,
    required this.userName,
    required this.idEstadisticas,
    required this.statsService,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: statsService,
      builder: (BuildContext context, _) {
        final PlayerStats stats = statsService.getStats(idEstadisticas);
        final int porcentaje = (stats.winRate * 100).round();

        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF0D0D1A),
            leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new), onPressed: onBack),
            title: Text('Estadísticas · $userName', overflow: TextOverflow.ellipsis),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600), // RNF-16
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: <Widget>[
                  // Tarjeta grande con el porcentaje de victorias
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: <Color>[Color(0xFFE63946), Color(0xFF6A1B9A)]),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      children: <Widget>[
                        Text(
                          '$porcentaje %',
                          style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w900),
                        ),
                        const Text('de victorias', style: TextStyle(color: Colors.white70, fontSize: 14)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: _TarjetaDato(
                            icono: Icons.style,
                            texto: 'Partidas jugadas',
                            valor: stats.gamesPlayed,
                            color: const Color(0xFF4CC9F0),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _TarjetaDato(
                            icono: Icons.emoji_events,
                            texto: 'Victorias',
                            valor: stats.wins,
                            color: const Color(0xFF2EC4B6),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: _TarjetaDato(
                            icono: Icons.close,
                            texto: 'Derrotas',
                            valor: stats.losses,
                            color: const Color(0xFFE63946),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _TarjetaDato(
                            icono: Icons.local_fire_department,
                            texto: 'Racha actual',
                            valor: stats.currentStreak,
                            color: const Color(0xFFFF9F1C),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _TarjetaDato(
                    icono: Icons.workspace_premium,
                    texto: 'Mejor racha',
                    valor: stats.bestStreak,
                    color: const Color(0xFFFFD60A),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TarjetaDato extends StatelessWidget {
  final IconData icono;
  final String texto;
  final int valor;
  final Color color;

  const _TarjetaDato({required this.icono, required this.texto, required this.valor, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF16163A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icono, color: color, size: 26),
          const SizedBox(height: 6),
          Text('$valor', style: TextStyle(color: color, fontSize: 26, fontWeight: FontWeight.w900)),
          Text(
            texto,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF9A9ACA), fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
