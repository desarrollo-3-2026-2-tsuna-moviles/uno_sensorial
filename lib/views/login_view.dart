import 'package:flutter/material.dart';
import '../models/app_user.dart';
import '../viewmodels/auth_viewmodel.dart';
import 'recuperar_password_view.dart';
import 'registro_view.dart';
import 'widgets/auth_layout.dart';

// Las otras vistas importan AppUser desde este archivo, por eso se re-exporta.
export '../models/app_user.dart';

/// Pantalla de Inicio de Sesión (RF-02).
/// Permite entrar con correo/contraseña (Firebase) o jugar sin cuenta en red local.
class LoginView extends StatefulWidget {
  final Function(AppUser user) onLogin;

  const LoginView({super.key, required this.onLogin});

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  final AuthViewModel _viewModel = AuthViewModel();
  final TextEditingController _correoController = TextEditingController();
  final TextEditingController _claveController = TextEditingController();
  final TextEditingController _nombreLocalController = TextEditingController();

  String _modo = 'cuenta'; // 'cuenta' o 'local'
  bool _ocultarClave = true;
  String? _errorCorreo;
  String? _errorClave;
  String? _errorNombreLocal;

  @override
  void dispose() {
    _viewModel.dispose();
    _correoController.dispose();
    _claveController.dispose();
    _nombreLocalController.dispose();
    super.dispose();
  }

  Future<void> _iniciarSesion() async {
    setState(() {
      _errorCorreo = _viewModel.validarCorreo(_correoController.text);
      _errorClave = _viewModel.validarClave(_claveController.text);
    });
    if (_errorCorreo != null || _errorClave != null) return;

    final AppUser? usuario = await _viewModel.iniciarSesion(_correoController.text, _claveController.text);
    if (usuario != null && mounted) {
      widget.onLogin(usuario);
    }
  }

  void _entrarSinCuenta() {
    final String nombre = _nombreLocalController.text.trim();
    if (nombre.isEmpty) {
      setState(() => _errorNombreLocal = 'Ingresa un nombre');
      return;
    }
    widget.onLogin(AppUser(name: nombre, initial: nombre[0].toUpperCase(), method: 'local'));
  }

  Future<void> _abrirRegistro() async {
    _viewModel.limpiarError();
    final AppUser? nuevo = await Navigator.of(context).push<AppUser>(
      MaterialPageRoute<AppUser>(builder: (_) => const RegistroView()),
    );
    if (nuevo != null && mounted) {
      widget.onLogin(nuevo);
    }
  }

  void _abrirRecuperar() {
    _viewModel.limpiarError();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecuperarPasswordView(correoInicial: _correoController.text.trim()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (BuildContext context, _) {
        return AuthLayout(
          subtitulo: _modo == 'cuenta' ? 'Inicia sesión para jugar' : 'Juega en red local sin cuenta',
          children: _modo == 'cuenta' ? _construirModoCuenta() : _construirModoLocal(),
        );
      },
    );
  }

  List<Widget> _construirModoCuenta() {
    return <Widget>[
      if (_viewModel.mensajeError.isNotEmpty) CajaError(mensaje: _viewModel.mensajeError),
      TextField(
        controller: _correoController,
        keyboardType: TextInputType.emailAddress,
        style: const TextStyle(color: Color(0xFFF0F0F0)),
        decoration: decoracionCampo('Correo electrónico', Icons.email_outlined, error: _errorCorreo),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _claveController,
        obscureText: _ocultarClave,
        style: const TextStyle(color: Color(0xFFF0F0F0)),
        onSubmitted: (_) => _iniciarSesion(),
        decoration: decoracionCampo(
          'Contraseña',
          Icons.lock_outline,
          error: _errorClave,
          sufijo: IconButton(
            icon: Icon(
              _ocultarClave ? Icons.visibility_off : Icons.visibility,
              color: const Color(0xFF7A7AAA),
              size: 20,
            ),
            onPressed: () => setState(() => _ocultarClave = !_ocultarClave),
          ),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: _viewModel.cargando ? null : _abrirRecuperar,
          child: const Text('¿Olvidaste tu contraseña?', style: TextStyle(color: Color(0xFF4CC9F0), fontSize: 13)),
        ),
      ),
      BotonPrincipal(texto: 'Iniciar sesión', cargando: _viewModel.cargando, onPressed: _iniciarSesion),
      const SizedBox(height: 10),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          const Text('¿No tienes cuenta?', style: TextStyle(color: Color(0xFF7A7AAA), fontSize: 13)),
          TextButton(
            onPressed: _viewModel.cargando ? null : _abrirRegistro,
            child: const Text(
              'Regístrate',
              style: TextStyle(color: Color(0xFFFFD60A), fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      Row(
        children: <Widget>[
          Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.1))),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Text('o', style: TextStyle(color: Color(0xFF7A7AAA), fontSize: 13)),
          ),
          Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.1))),
        ],
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _viewModel.cargando ? null : () => setState(() => _modo = 'local'),
        icon: const Icon(Icons.cast, size: 20),
        label: const Text('Red local / Sin cuenta', overflow: TextOverflow.ellipsis),
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFF0F0F0),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.2), width: 1.5),
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
      ),
    ];
  }

  List<Widget> _construirModoLocal() {
    return <Widget>[
      TextField(
        controller: _nombreLocalController,
        maxLength: 16,
        style: const TextStyle(color: Color(0xFFF0F0F0)),
        onSubmitted: (_) => _entrarSinCuenta(),
        decoration: decoracionCampo('Tu nombre (Ej: Jugador1)', Icons.person_outline, error: _errorNombreLocal),
      ),
      const SizedBox(height: 8),
      BotonPrincipal(texto: 'Entrar al juego', cargando: false, onPressed: _entrarSinCuenta),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () {
          setState(() {
            _modo = 'cuenta';
            _errorNombreLocal = null;
            _nombreLocalController.clear();
          });
        },
        child: const Text('← Volver', style: TextStyle(color: Color(0xFF7A7AAA))),
      ),
    ];
  }
}
