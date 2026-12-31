import 'package:flutter/material.dart';

import '../models/inventory.dart';
import '../theme/app_theme.dart';
import '../utils/date_only.dart';
import 'clay_surface.dart';
import 'app_feedback.dart';

/// Pedido abierto de un técnico, con la acción para cerrarlo.
class PartRequestCard extends StatefulWidget {
  const PartRequestCard({
    super.key,
    required this.request,
    required this.onAttend,
  });

  final PartRequest request;

  /// Devuelve null si salió bien, o el mensaje de error.
  final Future<String?> Function() onAttend;

  @override
  State<PartRequestCard> createState() => _PartRequestCardState();
}

class _PartRequestCardState extends State<PartRequestCard> {
  bool _attending = false;

  Future<void> _attend() async {
    // Antes del await: al atenderse, la tarjeta desaparece de la lista.
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _attending = true);
    final error = await widget.onAttend();
    if (error != null) {
      messenger.showSnackBar(appSnackBar(error, type: AppMessageType.error));
    }
    if (mounted) setState(() => _attending = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return ClayCard(
      borderColor: AppColors.signalAmber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${r.technicianName} pidió ${r.itemName}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            '${r.locationName} · ${formatDateTimeShort(r.createdAt)}',
            style: const TextStyle(color: AppColors.inkSecondary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _attending ? null : _attend,
            icon: const Icon(Icons.check, size: 18),
            label: const Text('Marcar como atendido'),
          ),
        ],
      ),
    );
  }
}
