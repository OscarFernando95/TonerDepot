import 'asset.dart';
import 'zone.dart';

/// Filtros del selector "Vincular activos": ciudad y luego cliente (el cliente depende de la ciudad), más texto
/// sin distinguir tildes. Lógica pura.
class AssetPicking {
  const AssetPicking._();

  static const noClient = 'Sin cliente';
  static const noCity = 'Sin ciudad';

  static String cityOf(Asset a) => a.cityName ?? noCity;
  static String clientOf(Asset a) => a.currentClientName ?? noClient;

  /// Valores distintos con cuántos activos tiene cada uno, en orden alfabético.
  static List<(String, int)> options(
    List<Asset> assets,
    String Function(Asset) key,
  ) {
    final counts = <String, int>{};
    for (final a in assets) {
      counts.update(key(a), (n) => n + 1, ifAbsent: () => 1);
    }
    return [for (final e in counts.entries) (e.key, e.value)]
      ..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
  }

  /// Ordenados por cliente, ciudad y sede, listos para agrupar.
  static List<Asset> filter(
    List<Asset> assets, {
    String? city,
    String? client,
    String query = '',
  }) {
    final words = ZoneCityPicking.normalize(query)
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    bool matches(Asset a) {
      if (city != null && cityOf(a) != city) return false;
      if (client != null && clientOf(a) != client) return false;
      if (words.isEmpty) return true;
      final text = ZoneCityPicking.normalize(
        [
          a.assetBrandName,
          a.model,
          a.serialNumber,
          a.currentClientName,
          a.currentClientLocationName,
          a.cityName,
          a.area,
        ].nonNulls.join(' '),
      );
      return words.every(text.contains);
    }

    String order(Asset a) => [
      clientOf(a),
      cityOf(a),
      a.currentClientLocationName ?? '',
      a.model,
      a.serialNumber,
    ].join('\u0000').toLowerCase();
    return assets.where(matches).toList()
      ..sort((a, b) => order(a).compareTo(order(b)));
  }
}
