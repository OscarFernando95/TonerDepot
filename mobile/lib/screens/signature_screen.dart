import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/signature_pad.dart';

/// Pantalla completa para que el cliente firme en el teléfono del técnico.
/// Devuelve los bytes PNG de la firma, o null si se cancela.
class SignatureScreen extends StatefulWidget {
  const SignatureScreen({super.key});

  static Future<Uint8List?> show(BuildContext context) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const SignatureScreen(),
      ),
    );
  }

  @override
  State<SignatureScreen> createState() => _SignatureScreenState();
}

class _SignatureScreenState extends State<SignatureScreen> {
  final _controller = SignatureController();
  Size _canvasSize = Size.zero;
  bool _exporting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() => _exporting = true);
    final bytes = await _controller.toPng(_canvasSize);
    if (!mounted) return;
    if (bytes == null) {
      setState(() => _exporting = false);
      return;
    }
    Navigator.of(context).pop(bytes);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.claySurface,
      appBar: AppBar(title: const Text('Firma del cliente')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Entrega el teléfono al cliente para que firme aquí',
                style: TextStyle(color: AppColors.inkSecondary),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.neutralSoft, width: 2),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SignaturePad(
                      controller: _controller,
                      onSize: (s) => _canvasSize = s,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => Row(
                  children: [
                    OutlinedButton(
                      onPressed: _controller.strokes.isEmpty
                          ? null
                          : _controller.clear,
                      child: const Text('Limpiar'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancelar'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: _controller.isEmpty || _exporting
                          ? null
                          : _confirm,
                      child: const Text('Confirmar'),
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
