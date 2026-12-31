import 'package:flutter/material.dart';

import '../models/service_ticket.dart';
import '../services/api_client.dart';
import '../services/inventory_api.dart';
import '../theme/app_theme.dart';
import 'part_picker_sheet.dart';
import 'quantity_stepper.dart';
import 'app_feedback.dart';

/// Editor de las piezas obligatorias de un ticket (solo personal): el técnico no podrá resolver el ticket sin
/// registrarlas. Espejo de RequiredPartsEditor.vue.
class RequiredPartsEditor extends StatelessWidget {
  const RequiredPartsEditor({
    super.key,
    required this.parts,
    required this.onChanged,
    this.assetId,
    this.clientLocationId,
    this.enabled = true,
  });

  final List<RequiredPart> parts;
  final ValueChanged<List<RequiredPart>> onChanged;
  final String? assetId;
  final String? clientLocationId;
  final bool enabled;

  Future<void> _add(BuildContext context) async {
    final option = await PartPickerSheet.show(
      context,
      api: InventoryApi(ApiClient.instance),
      assetId: assetId,
      clientLocationId: clientLocationId,
      title: 'Pieza obligatoria',
    );
    if (option == null) return;
    final index = parts.indexWhere((p) => p.itemId == option.itemId);
    if (index >= 0) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            '${option.name} ya está en la lista: ajusta su cantidad.',
            type: AppMessageType.warning,
          ),
        );
      }
    } else {
      onChanged([
        ...parts,
        RequiredPart(itemId: option.itemId, itemName: option.name, quantity: 1),
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (parts.isEmpty)
          const Text(
            'Sin piezas obligatorias: el técnico decide qué registra.',
            style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
          ),
        for (final p in parts)
          Row(
            children: [
              Expanded(child: Text(p.itemName)),
              if (enabled) ...[
                QuantityStepper(
                  value: p.quantity,
                  onChanged: (q) => onChanged([
                    for (final x in parts)
                      if (x.itemId == p.itemId)
                        RequiredPart(
                          itemId: x.itemId,
                          itemName: x.itemName,
                          quantity: q,
                        )
                      else
                        x,
                  ]),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Quitar',
                  onPressed: () => onChanged(
                    parts.where((x) => x.itemId != p.itemId).toList(),
                  ),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ] else
                Text('x${p.quantity}', style: AppTextStyles.tabularNumber),
            ],
          ),
        if (enabled)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _add(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Agregar pieza obligatoria'),
            ),
          ),
      ],
    );
  }
}
