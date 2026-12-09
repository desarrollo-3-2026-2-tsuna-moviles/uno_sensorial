import 'package:flutter/material.dart';
import '../viewmodels/auth_viewmodel.dart';
import 'widgets/auth_layout.dart';

/// Pantalla para recuperar la contraseña (RF-03).
/// Firebase envía un correo con un enlace para crear una contraseña nueva.
class RecuperarPasswordView extends StatefulWidget {
  final String correoInicial;

  const RecuperarPasswordView({super.key, this.correoInicial = ''});

  @override
  State<RecuperarPasswordView> createState() => _RecuperarPasswordViewState();
}

class _RecuperarPasswordViewState extends State<RecuperarPasswordView> {
  final AuthViewModel _viewModel = AuthViewModel();
  late final TextEditingController _correoController;
  String? _errorCorreo;
  bool _enviado = false;

  @override
  void initState() {
    super.initState();
    _correoController = TextEditingController(text: widget.correoInicial);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _correoController.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (_viewModel.cargando) return;
    setState(() => _errorCorreo = _viewModel.validarCorreo(_correoController.text));
    if (_errorCorreo != null) {
      _viewModel.limpiarError();
      return;
    }

    final bool ok = await _viewModel.recuperarClave(_correoController.text);
    if (ok && mounted) {
      setState(() => _enviado = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewModel,
      builder: (BuildContext context, _) {
        if (_enviado) {
          return AuthLayout(
            subtitulo: 'Revisa tu correo',
            children: <Widget>[
              const Icon(Icons.mark_email_read_outlined, color: Color(0xFF2EC4B6), size: 64),
              const SizedBox(height: 12),
              Text(
                'Enviamos un enlace a ${_correoController.text.trim()} para restablecer tu contraseña. '
                'Si no lo ves, revisa la carpeta de spam.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFF0F0F0), fontSize: 14),
              ),
              const SizedBox(height: 20),
              BotonPrincipal(
                texto: 'Volver al inicio de sesión',
                cargando: false,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          );
        }

        return PopScope(
          canPop: !_viewModel.cargando,
          child: AuthLayout(
            subtitulo: 'Recuperar contraseña',
          children: <Widget>[
            const Text(
              'Escribe el correo de tu cuenta y te enviaremos un enlace para crear una contraseña nueva.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF7A7AAA), fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (_viewModel.mensajeError.isNotEmpty) CajaError(mensaje: _viewModel.mensajeError),
            TextField(
              controller: _correoController,
              keyboardType: TextInputType.emailAddress,
              style: const TextStyle(color: Color(0xFFF0F0F0)),
              onSubmitted: (_) => _enviar(),
              decoration: decoracionCampo('Correo electrónico', Icons.email_outlined, error: _errorCorreo),
            ),
            const SizedBox(height: 20),
            BotonPrincipal(texto: 'Enviar enlace', cargando: _viewModel.cargando, onPressed: _enviar),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _viewModel.cargando ? null : () => Navigator.of(context).pop(),
              child: const Text('← Volver', style: TextStyle(color: Color(0xFF7A7AAA))),
            ),
          ],
          ),
        );
      },
    );
  }
}
