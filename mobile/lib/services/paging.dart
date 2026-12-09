import '../models/paged_result.dart';

/// Tamaño de página que pide el cliente (el servidor recorta a su máximo, 200).
const allPagesPageSize = 200;

/// Pide página tras página hasta agotar el listado. Los listados del portal Cliente se filtran y buscan en el teléfono
/// (como en la web), así que necesitan todo lo del cliente y no solo la primera página; el tope evita un bucle infinito.
Future<List<T>> fetchAllPages<T>(
  Future<PagedResult<T>> Function(int page, int pageSize) fetchPage, {
  int maxPages = 25,
}) async {
  final all = <T>[];
  for (var page = 1; page <= maxPages; page++) {
    final result = await fetchPage(page, allPagesPageSize);
    all.addAll(result.items);
    if (!result.hasMore) break;
  }
  return all;
}
