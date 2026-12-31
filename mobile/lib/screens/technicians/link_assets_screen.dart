import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import 'package:provider/provider.dart';

import '../../models/asset.dart';
import '../../models/asset_picking.dart';
import '../../state/technician_linked_assets_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/list_search_field.dart';

/// Selector de activos para vincular a un técnico: ciudad y cliente en cascada, búsqueda, agrupado por cliente y
/// selección múltiple. Espera un [TechnicianLinkedAssetsState] en el árbol.
class LinkAssetsScreen extends StatefulWidget {
  const LinkAssetsScreen({super.key});

  @override
  State<LinkAssetsScreen> createState() => _LinkAssetsScreenState();
}

class _LinkAssetsScreenState extends State<LinkAssetsScreen> {
  String? _city;
  String? _client;
  String _query = '';
  final Set<String> _selected = {};

  /// Para vaciar el campo de búsqueda al limpiar los filtros.
  int _resets = 0;

  void _clear() => setState(() {
    _city = null;
    _client = null;
    _query = '';
    _resets++;
  });

  void _toggle(Iterable<String> ids, bool select) => setState(() {
    select ? _selected.addAll(ids) : _selected.removeAll(ids);
  });

  Future<void> _link(List<String> ids) async {
    final state = context.read<TechnicianLinkedAssetsState>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final result = await state.linkMany(ids);
    if (!mounted) return;
    if (result.error == null) {
      messenger.showSnackBar(
        appSnackBar(
          result.count == 1
              ? '1 activo vinculado.'
              : '${result.count} activos vinculados.',
          type: AppMessageType.success,
        ),
      );
      navigator.pop();
    } else {
      messenger.showSnackBar(
        appSnackBar(
          result.count == 0
              ? result.error!
              : 'Se vincularon ${result.count} de ${ids.length}. ${result.error}',
          type: AppMessageType.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<TechnicianLinkedAssetsState>();
    final available = state.availableAssets;

    // Un filtro cuya opción ya no existe (se vinculó todo) deja de aplicar.
    final cities = AssetPicking.options(available, AssetPicking.cityOf);
    final city = cities.any((o) => o.$1 == _city) ? _city : null;
    final clients = AssetPicking.options(
      AssetPicking.filter(available, city: city),
      AssetPicking.clientOf,
    );
    final client = clients.any((o) => o.$1 == _client) ? _client : null;
    final results = AssetPicking.filter(
      available,
      city: city,
      client: client,
      query: _query,
    );
    final availableIds = {for (final a in available) a.id};
    final selected = _selected.where(availableIds.contains).toList();
    final filtering = city != null || client != null || _query.isNotEmpty;

    // Lista plana (encabezado de grupo o activo) para construir solo lo visible.
    final groups = <String, List<Asset>>{};
    for (final a in results) {
      groups
          .putIfAbsent(
            '${AssetPicking.clientOf(a)} · ${AssetPicking.cityOf(a)}',
            () => [],
          )
          .add(a);
    }
    final rows = <Object>[
      for (final group in groups.entries) ...[group, ...group.value],
    ];

    return Scaffold(
      appBar: AppBar(
        title: const ScreenTitle(
          icon: Icons.add_link,
          title: 'Vincular activos',
          subtitle: 'Elige los equipos',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                children: [
                  ListSearchField(
                    key: ValueKey(_resets),
                    hint: 'Serie, modelo, sede o área',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ListFilterDropdown(
                          key: ValueKey('city-$city-${cities.length}'),
                          label: 'Ciudad',
                          allLabel: 'Todas',
                          value: city,
                          options: [
                            for (final (name, n) in cities)
                              (name, '$name ($n)'),
                          ],
                          onChanged: (v) => setState(() {
                            _city = v;
                            _client = null;
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ListFilterDropdown(
                          key: ValueKey(
                            'client-$client-$city-${clients.length}',
                          ),
                          label: 'Cliente',
                          value: client,
                          options: [
                            for (final (name, n) in clients)
                              (name, '$name ($n)'),
                          ],
                          onChanged: (v) => setState(() => _client = v),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          results.length == 1
                              ? '1 resultado'
                              : '${results.length} resultados',
                          style: const TextStyle(
                            color: AppColors.inkSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      if (filtering)
                        TextButton(
                          onPressed: _clear,
                          child: const Text('Limpiar filtros'),
                        ),
                      if (results.isNotEmpty)
                        TextButton(
                          onPressed: () => _toggle(
                            results.map((a) => a.id),
                            !results.every((a) => _selected.contains(a.id)),
                          ),
                          child: Text(
                            results.every((a) => _selected.contains(a.id))
                                ? 'Quitar todos'
                                : 'Elegir todos',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: EmptyHint(
                        icon: Icons.search_off,
                        text: available.isEmpty
                            ? 'No hay activos instalados disponibles para vincular.'
                            : 'Ningún activo coincide con los filtros.',
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        if (row is Asset) return _assetTile(row);
                        final group = row as MapEntry<String, List<Asset>>;
                        final ids = group.value.map((a) => a.id);
                        final count = ids.where(_selected.contains).length;
                        return CheckboxListTile(
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          tristate: true,
                          value: count == 0
                              ? false
                              : (count == group.value.length ? true : null),
                          onChanged: (_) =>
                              _toggle(ids, count < group.value.length),
                          title: Text(
                            '${group.key} (${group.value.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: selected.isEmpty || state.busyWithAction
                    ? null
                    : () => _link(selected),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.link, size: 18),
                label: Text(
                  state.busyWithAction
                      ? 'Vinculando…'
                      : (selected.isEmpty
                            ? 'Elige activos para vincular'
                            : 'Vincular seleccionados (${selected.length})'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _assetTile(Asset asset) {
    final detail = [
      'Serie ${asset.serialNumber}',
      asset.currentClientLocationName,
      if (asset.area != null && asset.area!.isNotEmpty) 'Área ${asset.area}',
    ].nonNulls.join(' · ');
    final checked = _selected.contains(asset.id);
    return ClayCard(
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.symmetric(vertical: 4),
      borderColor: checked ? AppColors.signalBlue : null,
      child: CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        value: checked,
        onChanged: (v) => _toggle([asset.id], v ?? false),
        title: Text(
          '${asset.assetBrandName} ${asset.model}',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
        subtitle: Text(
          detail,
          style: const TextStyle(color: AppColors.inkSecondary, fontSize: 12.5),
        ),
      ),
    );
  }
}
