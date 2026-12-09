import 'package:flutter/material.dart';
import '../models/app_user.dart';
import '../viewmodels/auth_viewmodel.dart';
import 'widgets/auth_layout.dart';

/// Pantalla de Registro (RF-01).
/// Si la cuenta se crea bien, se cierra y devuelve el usuario con Navigator.pop.
class RegistroView extends StatefulWidget {
  const RegistroView({super.key});

  @override
  State<RegistroView> createState() => _RegistroViewState();
}

class _RegistroViewState extends State<RegistroView> {
  final AuthViewModel _viewModel = AuthViewModel();
  final TextEditingController _nombreController = TextEditingController();
  final TextEditingController _correoController = TextEditingController();
  final TextEditingController _claveController = TextEditingController();
  final TextEditingController _confirmacionController = TextEditingController();

  bool _ocultarClave = true;
  String? _errorNombre;
  String? _errorCorreo;
  String? _errorClave;
  String? _errorConfirmacion;

  @override
  void dispose() {
    _viewModel.dispose();
    _nombreController.dispose();
    _correoController.dispose();
    _claveController.dispose();
    _confirmacionController.dispose();
    super.dispose();
  }

  Future<void> _registrar() async {
    if (_viewModel.cargando) return;
    setState(() {
      _errorNombre = _viewModel.validarNombre(_nombreController.text);
      _errorCorreo = _viewModel.validarCorreo(_correoController.text);
      _errorClave = _viewModel.validarClave(_claveController.text);
      _errorConfirmacion = _viewModel.validarConfirmacion(_claveController.text, _confirmacionController.text);
    });
    if (_errorNombre != null || _errorCorreo != null || _errorClave != null || _errorConfirmacion != null) {
      _viewModel.limpiarError();
      return;
    }

    final AppUser? usuario = await _viewModel.registrar(
      _nombreController.text,
      _correoController.text,
      _claveController.text,
    );
    if (usuario != null && mounted) {
      Navigator.of(context).pop(usuario);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (BuildContext context, _) {
        return PopScope(
          canPop: !_viewModel.cargando,
          child: AuthLayout(
          subtitulo: 'Crea tu cuenta de jugador',
          children: <Widget>[
            if (_viewModel.mensajeError.isNotEmpty) CajaError(mensaje: _viewModel.mensajeError),
            TextField(
              controller: _nombreController,
              maxLength: 16,
              style: const TextStyle(color: Color(0xFFF0F0F0)),
              decoration: decoracionCampo('Nombre de jugador', Icons.person_outline, error: _errorNombre),
            ),
            const SizedBox(height: 4),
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
              decoration: decoracionCampo(
                'Contraseña (mínimo 6)',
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
            const SizedBox(height: 12),
            TextField(
              controller: _confirmacionController,
              obscureText: _ocultarClave,
              style: const TextStyle(color: Color(0xFFF0F0F0)),
              onSubmitted: (_) => _registrar(),
              decoration: decoracionCampo('Confirmar contraseña', Icons.lock_reset, error: _errorConfirmacion),
            ),
            const SizedBox(height: 20),
            BotonPrincipal(texto: 'Crear cuenta', cargando: _viewModel.cargando, onPressed: _registrar),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _viewModel.cargando ? null : () => Navigator.of(context).pop(),
              child: const Text('← Ya tengo cuenta', style: TextStyle(color: Color(0xFF7A7AAA))),
            ),
          ],
          ),
        );
      },
    );
  }
}
