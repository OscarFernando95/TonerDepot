import 'package:flutter/foundation.dart';

import '../models/asset.dart';
import '../models/technician_asset.dart';
import '../services/api_client.dart';
import '../services/realtime_service.dart';
import '../services/asset_api.dart';
import '../services/technician_management_api.dart';

/// Activos vinculados explícitamente a un técnico — gobierna qué ve en
/// "Lectura de contadores" en la app (ver AssetService.ListForMeterReadingAsync,
/// backend). Independiente de TechnicianZonesState: la cobertura por
/// ciudad ya no otorga visibilidad de activos por sí sola.
///
/// GET /assets no tiene filtro server-side (mismo comentario que
/// AssetsListState) — así que el catálogo completo de activos Instalado se
/// trae paginando hasta el final y el buscador de la UI filtra client-side.
class TechnicianLinkedAssetsState extends ChangeNotifier {
  TechnicianLinkedAssetsState(ApiClient client, this.technicianId)
    : _api = TechnicianManagementApi(client),
      _assetApi = AssetApi(client) {
    // Cambios hechos desde otro usuario/dispositivo (o un resync tras reconexión): recarga silenciosa.
    _unsubscribe = RealtimeService.instance.subscribe(
      ['TechnicianAsset', 'Asset'],
      (e) {
        if (busyWithAction) return;
        // Un vínculo nuevo solo cambia la lista de vinculados; un activo que cambia de estado puede
        // cambiar también los candidatos (instalados), que es la parte cara.
        if (e.entity == 'TechnicianAsset') {
          _reloadLinked();
        } else {
          load(silent: true);
        }
      },
    );
  }

  final TechnicianManagementApi _api;
  final AssetApi _assetApi;
  final String technicianId;
  static const _pageSize = 100;

  late final VoidCallback _unsubscribe;

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  bool loading = false;
  bool busyWithAction = false;
  String? error;
  List<TechnicianAsset> linked = [];
  List<Asset> _installedAssets = [];

  /// Activos instalados que todavía no tiene vinculados (los filtros del selector van en [AssetPicking]).
  List<Asset> get availableAssets {
    final linkedIds = linked.map((l) => l.assetId).toSet();
    return _installedAssets.where((a) => !linkedIds.contains(a.id)).toList();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      loading = true;
      error = null;
      notifyListeners();
    }
    try {
      final results = await Future.wait([
        _api.getLinkedAssets(technicianId),
        _loadAllInstalledAssets(),
      ]);
      linked = results[0] as List<TechnicianAsset>;
    } catch (e, st) {
      debugPrint('TechnicianLinkedAssetsState.load failed: $e\n$st');
      if (!silent) {
        error = e is ApiException
            ? e.message
            : 'No se pudieron cargar los activos vinculados.';
      }
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> _reloadLinked() async {
    try {
      linked = await _api.getLinkedAssets(technicianId);
      notifyListeners();
    } catch (e, st) {
      debugPrint('TechnicianLinkedAssetsState._reloadLinked failed: $e\n$st');
    }
  }

  Future<void> _loadAllInstalledAssets() async {
    final all = <Asset>[];
    var page = 1;
    while (true) {
      final result = await _assetApi.listCatalog(
        page: page,
        pageSize: _pageSize,
      );
      all.addAll(result.items.where((a) => a.lifecycleStatus == 'Instalado'));
      if (!result.hasMore) break;
      page += 1;
    }
    _installedAssets = all;
  }

  /// Vincula uno a uno los activos elegidos (el servidor no tiene carga por lotes). Se detiene en el primer
  /// error; lo ya vinculado queda y `count` dice cuántos fueron.
  Future<({int count, String? error})> linkMany(List<String> assetIds) async {
    busyWithAction = true;
    notifyListeners();
    var count = 0;
    try {
      for (final assetId in assetIds) {
        final added = await _api.linkAsset(technicianId, assetId);
        linked = [...linked.where((l) => l.id != added.id), added];
        count++;
        notifyListeners();
      }
      return (count: count, error: null);
    } catch (e, st) {
      debugPrint('TechnicianLinkedAssetsState.linkMany failed: $e\n$st');
      return (
        count: count,
        error: e is ApiException
            ? e.message
            : 'No se pudieron vincular todos los activos.',
      );
    } finally {
      busyWithAction = false;
      notifyListeners();
    }
  }

  Future<String?> unlinkAsset(String technicianAssetId) async {
    busyWithAction = true;
    notifyListeners();
    try {
      await _api.unlinkAsset(technicianId, technicianAssetId);
      linked = linked.where((l) => l.id != technicianAssetId).toList();
      return null;
    } catch (e, st) {
      debugPrint('TechnicianLinkedAssetsState.unlinkAsset failed: $e\n$st');
      return e is ApiException ? e.message : 'No se pudo quitar el activo.';
    } finally {
      busyWithAction = false;
      notifyListeners();
    }
  }
}
