import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../widgets/screen_title.dart';

import '../theme/app_theme.dart';
import '../widgets/signature_pad.dart';
import '../widgets/work_card_frame.dart';

/// Firma recogida: PNG más quién firmó y su cargo.
class SignatureResult {
  const SignatureResult(this.png, this.signerName, this.signerRole);

  final Uint8List png;
  final String signerName;
  final String signerRole;
}

/// Pantalla completa para que el cliente firme en el teléfono del técnico.
/// Devuelve la firma con nombre y cargo, o null si se cancela.
class SignatureScreen extends StatefulWidget {
  const SignatureScreen({super.key});

  static Future<SignatureResult?> show(BuildContext context) {
    return Navigator.of(context).push<SignatureResult>(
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
  final _nameController = TextEditingController();
  final _roleController = TextEditingController();
  Size _canvasSize = Size.zero;
  bool _exporting = false;

  @override
  void dispose() {
    _controller.dispose();
    _nameController.dispose();
    _roleController.dispose();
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
    Navigator.of(context).pop(
      SignatureResult(
        bytes,
        _nameController.text.trim(),
        _roleController.text.trim(),
      ),
    );
  }

  bool get _canConfirm =>
      !_controller.isEmpty &&
      _nameController.text.trim().isNotEmpty &&
      _roleController.text.trim().isNotEmpty &&
      !_exporting;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.claySurface,
      appBar: AppBar(
        title: const ScreenTitle(
          icon: Icons.draw_outlined,
          title: 'Firma del cliente',
          subtitle: 'Conformidad del servicio',
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const WorkCallout(
                'Entrega el teléfono al cliente para que firme aquí',
                highlight: true,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _nameController,
                      maxLength: 150,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Nombre de quien firma *',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _roleController,
                      maxLength: 100,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Cargo *',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.signalBlue, width: 2),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      children: [
                        // Guía detrás del trazo; desaparece al empezar a firmar y no sale en la imagen.
                        ListenableBuilder(
                          listenable: _controller,
                          builder: (context, _) => _controller.strokes.isEmpty
                              ? const Center(
                                  child: Text(
                                    'Firme aquí con el dedo',
                                    style: TextStyle(
                                      color: AppColors.neutral,
                                      fontSize: 16,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        SignaturePad(
                          controller: _controller,
                          onSize: (s) => _canvasSize = s,
                        ),
                      ],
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
                      onPressed: _canConfirm ? _confirm : null,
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
