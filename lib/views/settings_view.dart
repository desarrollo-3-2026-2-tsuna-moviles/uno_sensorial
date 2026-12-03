import 'package:flutter/material.dart';
import '../models/skin_model.dart';
import '../viewmodels/settings_viewmodel.dart';
import 'login_view.dart';
import 'skins_view.dart';

/// Pantalla de Configuración.
/// RF-07 sonido, RF-08 sensibilidad, RF-06 acceso a skins y RF-04 cerrar sesión.
class SettingsView extends StatelessWidget {
  final AppUser user;
  final SettingsViewModel ajustes;
  final VoidCallback onBack;
  final VoidCallback onLogout;

  const SettingsView({
    super.key,
    required this.user,
    required this.ajustes,
    required this.onBack,
    required this.onLogout,
  });

  void _confirmarCerrarSesion(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Seguro que quieres cerrar sesión?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              onLogout();
            },
            child: const Text('Cerrar sesión', style: TextStyle(color: Color(0xFFE63946))),
          ),
        ],
      ),
    );
  }

  void _confirmarRestablecer(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Restablecer de fábrica'),
        content: const Text('La sensibilidad de inclinación, sacudida y giro volverá a los valores iniciales.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              ajustes.restablecerSensibilidad();
            },
            child: const Text('Restablecer'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[Color(0xFF0D0D1A), Color(0xFF12122E), Color(0xFF0D1A2E)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: ListenableBuilder(
            listenable: ajustes,
            builder: (BuildContext context, _) {
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600), // RNF-16: tablets
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: <Widget>[
                      _Cabecera(titulo: 'Configuración', onBack: onBack),
                      const SizedBox(height: 8),
                      _TarjetaPerfil(user: user),
                      const SizedBox(height: 14),

                      // ------------------------------------------------ RF-07
                      _Seccion(
                        titulo: 'Sonido',
                        icono: Icons.volume_up,
                        children: <Widget>[
                          _FilaSwitch(
                            texto: 'Música',
                            valor: ajustes.musicaActiva,
                            onChanged: ajustes.cambiarMusicaActiva,
                          ),
                          _FilaSlider(
                            texto: 'Volumen de música',
                            valor: ajustes.volumenMusica,
                            min: 0,
                            max: 1,
                            etiqueta: '${(ajustes.volumenMusica * 100).round()} %',
                            habilitado: ajustes.musicaActiva,
                            onChanged: ajustes.cambiarVolumenMusica,
                          ),
                          _FilaSwitch(
                            texto: 'Efectos de sonido',
                            valor: ajustes.efectosActivos,
                            onChanged: ajustes.cambiarEfectosActivos,
                          ),
                          _FilaSlider(
                            texto: 'Volumen de efectos',
                            valor: ajustes.volumenEfectos,
                            min: 0,
                            max: 1,
                            etiqueta: '${(ajustes.volumenEfectos * 100).round()} %',
                            habilitado: ajustes.efectosActivos,
                            onChanged: ajustes.cambiarVolumenEfectos,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // ------------------------------------------------ RF-08
                      _Seccion(
                        titulo: 'Sensibilidad de sensores',
                        icono: Icons.screen_rotation,
                        children: <Widget>[
                          _FilaSlider(
                            texto: 'Inclinación (lanzar carta)',
                            valor: ajustes.sensibilidadInclinacion,
                            min: 1,
                            max: 10,
                            divisiones: 9,
                            etiqueta: ajustes.sensibilidadInclinacion.round().toString(),
                            onChanged: ajustes.cambiarSensibilidadInclinacion,
                          ),
                          _FilaSlider(
                            texto: 'Sacudida (cantar UNO)',
                            valor: ajustes.sensibilidadSacudida,
                            min: 1,
                            max: 10,
                            divisiones: 9,
                            etiqueta: ajustes.sensibilidadSacudida.round().toString(),
                            onChanged: ajustes.cambiarSensibilidadSacudida,
                          ),
                          _FilaSlider(
                            texto: 'Giro (reversa)',
                            valor: ajustes.sensibilidadGiro,
                            min: 1,
                            max: 10,
                            divisiones: 9,
                            etiqueta: ajustes.sensibilidadGiro.round().toString(),
                            onChanged: ajustes.cambiarSensibilidadGiro,
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                            child: OutlinedButton.icon(
                              onPressed: () => _confirmarRestablecer(context),
                              icon: const Icon(Icons.restart_alt, size: 20),
                              label: const Text('Restablecer de fábrica'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFFD60A),
                                side: const BorderSide(color: Color(0x66FFD60A)),
                                minimumSize: const Size(double.infinity, 44),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // ------------------------------------------------ RF-06
                      _Seccion(
                        titulo: 'Apariencia',
                        icono: Icons.palette,
                        children: <Widget>[
                          ListTile(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => SkinsView(ajustes: ajustes)),
                              );
                            },
                            leading: Container(
                              width: 28,
                              height: 40,
                              decoration: BoxDecoration(
                                color: CatalogoSkins.reversoActual.color,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: Colors.white, width: 1.5),
                              ),
                            ),
                            title: const Text(
                              'Skins de cartas y mesa',
                              style: TextStyle(color: Color(0xFFF0F0F0), fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              '${CatalogoSkins.reversoActual.nombre} · ${CatalogoSkins.tapeteActual.nombre}',
                              style: const TextStyle(color: Color(0xFF7A7AAA), fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right, color: Color(0xFF7A7AAA)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // ------------------------------------------------ RF-04
                      ElevatedButton.icon(
                        onPressed: () => _confirmarCerrarSesion(context),
                        icon: const Icon(Icons.logout),
                        label: const Text('Cerrar sesión', style: TextStyle(fontWeight: FontWeight.w800)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE63946),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Cabecera extends StatelessWidget {
  final String titulo;
  final VoidCallback onBack;

  const _Cabecera({required this.titulo, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          InkWell(
            onTap: onBack,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: const Icon(Icons.arrow_back_ios_new, color: Color(0xFFF0F0F0), size: 16),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              titulo,
              style: const TextStyle(color: Color(0xFFF0F0F0), fontWeight: FontWeight.w900, fontSize: 22),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _TarjetaPerfil extends StatelessWidget {
  final AppUser user;

  const _TarjetaPerfil({required this.user});

  @override
  Widget build(BuildContext context) {
    final bool tieneCuenta = user.method == 'firebase';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            const Color(0xFFE63946).withValues(alpha: 0.15),
            const Color(0xFF1A1040).withValues(alpha: 0.8),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE63946).withValues(alpha: 0.2)),
      ),
      child: Row(
        children: <Widget>[
          CircleAvatar(
            radius: 27,
            backgroundColor: const Color(0xFFE63946),
            child: Text(
              user.initial,
              style: const TextStyle(color: Color(0xFFFFD60A), fontWeight: FontWeight.w900, fontSize: 24),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  user.name,
                  style: const TextStyle(color: Color(0xFFF0F0F0), fontWeight: FontWeight.w900, fontSize: 18),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  tieneCuenta ? user.email : 'Usuario local (sin cuenta)',
                  style: const TextStyle(color: Color(0xFF7A7AAA), fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  final String titulo;
  final IconData icono;
  final List<Widget> children;

  const _Seccion({required this.titulo, required this.icono, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(icono, color: const Color(0xFFFFD60A), size: 20),
                const SizedBox(width: 8),
                Text(
                  titulo,
                  style: const TextStyle(color: Color(0xFFF0F0F0), fontWeight: FontWeight.w900, fontSize: 16),
                ),
              ],
            ),
          ),
          Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
          ...children,
        ],
      ),
    );
  }
}

class _FilaSwitch extends StatelessWidget {
  final String texto;
  final bool valor;
  final ValueChanged<bool> onChanged;

  const _FilaSwitch({required this.texto, required this.valor, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: Text(texto, style: const TextStyle(color: Color(0xFFF0F0F0), fontSize: 15)),
      value: valor,
      activeThumbColor: const Color(0xFFE63946),
      onChanged: onChanged,
    );
  }
}

class _FilaSlider extends StatelessWidget {
  final String texto;
  final double valor;
  final double min;
  final double max;
  final int? divisiones;
  final String etiqueta;
  final bool habilitado;
  final ValueChanged<double> onChanged;

  const _FilaSlider({
    required this.texto,
    required this.valor,
    required this.min,
    required this.max,
    required this.etiqueta,
    required this.onChanged,
    this.divisiones,
    this.habilitado = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(
                    color: habilitado ? const Color(0xFFF0F0F0) : const Color(0xFF55557A),
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                etiqueta,
                style: const TextStyle(color: Color(0xFFFFD60A), fontWeight: FontWeight.bold),
              ),
            ],
          ),
          Slider(
            value: valor.clamp(min, max),
            min: min,
            max: max,
            divisions: divisiones,
            activeColor: const Color(0xFFE63946),
            onChanged: habilitado ? onChanged : null,
          ),
        ],
      ),
    );
  }
}
