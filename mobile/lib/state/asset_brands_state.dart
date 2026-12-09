import 'package:flutter/foundation.dart';

import '../models/asset_brand.dart';
import '../services/api_client.dart';
import '../services/realtime_service.dart';
import '../services/asset_brand_api.dart';

class AssetBrandsState extends ChangeNotifier {
  AssetBrandsState(ApiClient client) : _api = AssetBrandApi(client) {
    _subscribe();
  }

  final AssetBrandApi _api;

  VoidCallback? _unsubscribe;
  bool _disposed = false;

  // Cambios del catálogo hechos desde otro dispositivo o la web: recarga sin tapar la lista.
  void _subscribe() {
    _unsubscribe = RealtimeService.instance.subscribe([
      'Catalog',
    ], (_) => load(silent: true));
  }

  @override
  void dispose() {
    _disposed = true;
    _unsubscribe?.call();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  bool loading = false;
  bool busyWithAction = false;
  String? error;
  List<AssetBrand> brands = [];

  Future<void> load({bool silent = false}) async {
    if (!silent) loading = true;
    error = null;
    notifyListeners();
    try {
      brands = await _api.list();
    } catch (e, st) {
      debugPrint('AssetBrandsState.load failed: $e\n$st');
      error = e is ApiException
          ? e.message
          : 'No se pudieron cargar las marcas.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<String?> addBrand(String name) async {
    busyWithAction = true;
    notifyListeners();
    try {
      final created = await _api.create(name);
      brands = [...brands, created];
      return null;
    } catch (e, st) {
      debugPrint('AssetBrandsState.addBrand failed: $e\n$st');
      return e is ApiException ? e.message : 'No se pudo crear la marca.';
    } finally {
      busyWithAction = false;
      notifyListeners();
    }
  }
}
