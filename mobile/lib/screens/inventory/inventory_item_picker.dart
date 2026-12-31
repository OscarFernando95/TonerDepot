import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/inventory_admin.dart';
import '../../services/api_client.dart';
import '../../state/inventory_state.dart';
import '../../widgets/sheet_frame.dart';

/// Selector de ítem con búsqueda (debounce) sobre los ítems activos. Devuelve el ítem elegido.
class ItemPickerSheet extends StatefulWidget {
  const ItemPickerSheet({super.key, required this.state});
  final InventoryState state;

  @override
  State<ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends State<ItemPickerSheet> {
  static const _debounce = Duration(milliseconds: 350);
  final _controller = TextEditingController();
  Timer? _timer;
  int _req = 0;
  bool _loading = true;
  String? _error;
  List<InventoryItem> _results = [];

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    _timer?.cancel();
    _timer = Timer(_debounce, _search);
  }

  Future<void> _search() async {
    final id = ++_req;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.state.searchActiveItems(_controller.text);
      if (!mounted || id != _req) return;
      setState(() {
        _results = items;
        _loading = false;
      });
    } catch (e, st) {
      debugPrint('ItemPickerSheet._search failed: $e\n$st');
      if (!mounted || id != _req) return;
      setState(() {
        _error = e is ApiException ? e.message : 'No se pudo buscar.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SearchSheetFrame(
      icon: Icons.manage_search,
      title: 'Elegir ítem',
      description: 'Solo aparecen los ítems activos del catálogo.',
      controller: _controller,
      onChanged: _onChanged,
      loading: _loading,
      error: _error,
      onRetry: _search,
      children: [
        for (final item in _results)
          PickerCard(
            icon: inventoryCategoryIcon(item.category),
            title: item.name,
            subtitle: inventoryCategoryLabel(item.category),
            onTap: () => Navigator.of(context).pop(item),
          ),
      ],
    );
  }
}
