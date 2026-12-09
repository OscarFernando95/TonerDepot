import 'package:flutter/widgets.dart';

import '../models/inventory.dart';
import '../services/api_client.dart';
import '../services/inventory_api.dart';
import '../services/realtime_service.dart';

/// Pedidos de repuestos abiertos (staff). Lo crea AppShell: alimenta el punto de aviso de "Técnicos" y las tarjetas
/// de esa pantalla. Se recarga con el tiempo real y al volver a la app.
class PartRequestsState extends ChangeNotifier with WidgetsBindingObserver {
  PartRequestsState(this._api) {
    WidgetsBinding.instance.addObserver(this);
    _unsubscribe = RealtimeService.instance.subscribe([
      'PartRequest',
    ], (_) => load());
  }

  // Tope de páginas por recarga: de sobra para los pedidos abiertos, y nunca un ciclo sin fin.
  static const _maxPages = 10;

  final InventoryApi _api;
  late final VoidCallback _unsubscribe;
  int _loadId = 0;
  bool _disposed = false;

  List<PartRequest> requests = [];
  String? error;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  Future<void> load() async {
    final id = ++_loadId;
    try {
      final all = <PartRequest>[];
      for (var page = 1; page <= _maxPages; page++) {
        final result = await _api.listPartRequests(page: page);
        all.addAll(result.items);
        if (!result.hasMore) break;
      }
      // Una respuesta vieja no pisa a una recarga posterior.
      if (_disposed || id != _loadId) return;
      requests = all;
      error = null;
    } catch (e, st) {
      debugPrint('PartRequestsState.load failed: $e\n$st');
      if (_disposed || id != _loadId) return;
      error = e is ApiException
          ? e.message
          : 'No se pudieron cargar los pedidos de repuestos.';
    }
    notifyListeners();
  }

  /// Devuelve null si quedó atendido, o el mensaje de error.
  Future<String?> attend(String id) async {
    try {
      await _api.attendPartRequest(id);
    } catch (e, st) {
      debugPrint('PartRequestsState.attend failed: $e\n$st');
      return e is ApiException
          ? e.message
          : 'No se pudo marcar el pedido como atendido.';
    }
    if (_disposed) return null;
    requests = [
      for (final r in requests)
        if (r.id != id) r,
    ];
    notifyListeners();
    await load();
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _unsubscribe();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
