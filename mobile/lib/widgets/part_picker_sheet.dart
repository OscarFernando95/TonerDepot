import 'dart:async';

import 'package:flutter/material.dart';

import '../models/inventory.dart';
import '../models/inventory_admin.dart';
import '../services/api_client.dart';
import '../services/inventory_api.dart';
import '../theme/app_theme.dart';
import 'part_request_button.dart';
import 'sheet_frame.dart';

/// Hoja con búsqueda (con debounce) sobre /inventory/parts para elegir un ítem. Devuelve la opción elegida.
/// Con [category] = 'Toner' la usa el formulario de tóner; sin categoría, el "Agregar repuesto" del check-out.
class PartPickerSheet extends StatefulWidget {
  const PartPickerSheet({
    super.key,
    required this.api,
    this.assetId,
    this.clientLocationId,
    this.category,
    this.title = 'Agregar repuesto',
    this.onRequested,
  });

  /// Avisa que se pidió un ítem desde la búsqueda (aunque no se elija).
  final ValueChanged<String>? onRequested;

  final InventoryApi api;
  final String? assetId;
  final String? clientLocationId;
  final String? category;
  final String title;

  static Future<PartOption?> show(
    BuildContext context, {
    required InventoryApi api,
    String? assetId,
    String? clientLocationId,
    String? category,
    String title = 'Agregar repuesto',
    ValueChanged<String>? onRequested,
  }) {
    return showAppSheet<PartOption>(
      context,
      (_) => PartPickerSheet(
        api: api,
        assetId: assetId,
        clientLocationId: clientLocationId,
        category: category,
        title: title,
        onRequested: onRequested,
      ),
    );
  }

  @override
  State<PartPickerSheet> createState() => _PartPickerSheetState();
}

class _PartPickerSheetState extends State<PartPickerSheet> {
  static const _debounce = Duration(milliseconds: 350);

  final _searchController = TextEditingController();
  Timer? _timer;
  int _requestId = 0;
  bool _loading = true;
  String? _error;
  List<PartOption> _results = [];
  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    _timer?.cancel();
    _timer = Timer(_debounce, _search);
  }

  Future<void> _search() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.api.searchParts(
        assetId: widget.assetId,
        clientLocationId: widget.clientLocationId,
        search: _searchController.text,
        category: widget.category,
      );
      // Una respuesta vieja no pisa a la de una búsqueda posterior.
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = page.items;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e, st) {
      debugPrint('PartPickerSheet._search failed: $e\n$st');
      if (!mounted || id != _requestId) return;
      setState(() {
        _error = e is ApiException ? e.message : 'No se pudo buscar.';
        _loading = false;
      });
    }
  }

  void _markRequested(String itemId) {
    widget.onRequested?.call(itemId);
    if (!mounted) return;
    setState(() {
      _results = [
        for (final o in _results) o.itemId == itemId ? o.markRequested() : o,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    return SearchSheetFrame(
      icon: inventoryCategoryIcon(widget.category ?? 'Repuesto'),
      title: widget.title,
      description: 'Se elige lo que tiene stock; lo demás se puede pedir.',
      controller: _searchController,
      onChanged: _onChanged,
      loading: _loading,
      error: _error,
      onRetry: _search,
      children: [
        for (final option in _results) _optionCard(option),
        if (_hasMore)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Hay más resultados: afina la búsqueda.',
              style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _optionCard(PartOption option) {
    final available = option.stock > 0;
    return PickerCard(
      icon: inventoryCategoryIcon(option.category),
      accent: available ? AppColors.signalBlue : AppColors.neutral,
      title: option.name,
      subtitle: inventoryCategoryLabel(option.category),
      // Sin saldo no se puede elegir (el botón de pedirlo sigue activo).
      onTap: available ? () => Navigator.of(context).pop(option) : null,
      trailing: Text(
        'Stock: ${option.stock}',
        style: AppTextStyles.tabularNumber.copyWith(
          color: available ? AppColors.inkSecondary : AppColors.signalRed,
          fontWeight: FontWeight.w600,
        ),
      ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!available)
            const Text(
              'Sin stock',
              style: TextStyle(color: AppColors.signalRed, fontSize: 12),
            ),
          PartRequestButton(
            key: ValueKey('request-${option.itemId}'),
            api: widget.api,
            itemId: option.itemId,
            assetId: widget.assetId,
            clientLocationId: widget.clientLocationId,
            canRequest: option.canRequest,
            requested: option.requested,
            onRequested: () => _markRequested(option.itemId),
          ),
        ],
      ),
    );
  }
}
