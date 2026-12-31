import 'package:flutter/material.dart';

/// Pide el motivo para reabrir un ticket resuelto. Devuelve null si se cancela.
Future<String?> showReopenDialog(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _ReopenDialog());

class _ReopenDialog extends StatefulWidget {
  const _ReopenDialog();

  @override
  State<_ReopenDialog> createState() => _ReopenDialogState();
}

class _ReopenDialogState extends State<_ReopenDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reabrir ticket'),
      content: TextField(
        controller: _reason,
        autofocus: true,
        minLines: 3,
        maxLines: 5,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: '¿Qué faltó?',
          hintText: 'El técnico verá este mensaje en el ticket.',
          alignLabelWithHint: true,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _reason.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_reason.text.trim()),
          child: const Text('Reabrir'),
        ),
      ],
    );
  }
}
