import 'package:flutter/material.dart';

import '../models/inventory_admin.dart';
import '../theme/app_theme.dart';

/// Filtro dependiente marca → modelo de equipo. La marca sola no filtra: solo acota la lista de modelos.
class AssetModelFilter extends StatelessWidget {
  const AssetModelFilter({
    super.key,
    required this.models,
    required this.brandId,
    required this.modelId,
    required this.onBrandChanged,
    required this.onModelChanged,
    this.error,
    this.onRetry,
  });

  final List<CompatibilityModel> models;
  final String? brandId;
  final String? modelId;
  final ValueChanged<String?> onBrandChanged;
  final ValueChanged<String?> onModelChanged;
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null && models.isEmpty) {
      return Row(
        children: [
          Expanded(
            child: Text(
              error!,
              style: const TextStyle(color: AppColors.signalRed, fontSize: 12),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Reintentar')),
        ],
      );
    }
    final brands = {for (final m in models) m.brandId: m.brandName};
    // Un valor que ya no está en la lista (marca o modelo borrado) rompería el desplegable.
    final brand = brands.containsKey(brandId) ? brandId : null;
    final brandModels = [
      for (final m in models)
        if (m.brandId == brand) m,
    ];
    final model = brandModels.any((m) => m.id == modelId) ? modelId : null;
    return Row(
      children: [
        Expanded(
          child: _dropdown(
            key: ValueKey('brand-$brand'),
            label: 'Marca del equipo',
            allLabel: 'Todas',
            value: brand,
            options: [for (final b in brands.entries) (b.key, b.value)],
            onChanged: onBrandChanged,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _dropdown(
            key: ValueKey('model-$brand-$model'),
            label: 'Modelo',
            allLabel: brand == null ? 'Elige marca' : 'Todos',
            value: model,
            options: [for (final m in brandModels) (m.id, m.name)],
            onChanged: brand == null ? null : onModelChanged,
          ),
        ),
      ],
    );
  }

  Widget _dropdown({
    required Key key,
    required String label,
    required String allLabel,
    required String? value,
    required List<(String, String)> options,
    required ValueChanged<String?>? onChanged,
  }) => DropdownButtonFormField<String?>(
    key: key,
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      DropdownMenuItem(
        value: null,
        child: Text(allLabel, overflow: TextOverflow.ellipsis),
      ),
      for (final o in options)
        DropdownMenuItem(
          value: o.$1,
          child: Text(o.$2, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );
}
