import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/inventory_api.dart';
import '../theme/app_theme.dart';

/// "Pedir repuesto" sobre un ítem con stock bajo; ya pedido muestra "Pedido enviado". Sin nada que ofrecer no ocupa
/// espacio. El error se muestra aquí mismo (un SnackBar quedaría tapado por las hojas modales). Quien lo use debe
/// darle una key por ítem: el estado "enviado" no puede pasar a otra fila.
class PartRequestButton extends StatefulWidget {
  const PartRequestButton({
    super.key,
    required this.api,
    required this.itemId,
    this.assetId,
    this.clientLocationId,
    this.inventoryLocationId,
    required this.canRequest,
    required this.requested,
    this.onRequested,
  });

  final InventoryApi api;
  final String itemId;
  final String? assetId;
  final String? clientLocationId;
  final String? inventoryLocationId;
  final bool canRequest;
  final bool requested;
  final VoidCallback? onRequested;

  @override
  State<PartRequestButton> createState() => _PartRequestButtonState();
}

class _PartRequestButtonState extends State<PartRequestButton> {
  bool _sending = false;
  bool _sent = false;
  String? _error;

  Future<void> _send() async {
    // El botón no se deshabilita mientras envía: deshabilitado, el toque pasaría a la fila y elegiría el ítem.
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.api.requestPart(
        itemId: widget.itemId,
        assetId: widget.assetId,
        clientLocationId: widget.clientLocationId,
        inventoryLocationId: widget.inventoryLocationId,
      );
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sent = true;
      });
      widget.onRequested?.call();
    } catch (e, st) {
      debugPrint('PartRequestButton._send failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e is ApiException ? e.message : 'No se pudo enviar el pedido.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.requested || _sent) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline, size: 16),
            SizedBox(width: 4),
            Text(
              'Pedido enviado',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    }
    if (!widget.canRequest) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _send,
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          icon: const Icon(Icons.add_shopping_cart, size: 16),
          label: Text(_sending ? 'Enviando…' : 'Pedir repuesto'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: const TextStyle(color: AppColors.signalRed, fontSize: 12),
          ),
      ],
    );
  }
}
