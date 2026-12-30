import 'package:flutter/material.dart';

import '../../models/inventory_admin.dart';
import '../../services/api_client.dart';
import '../../services/inventory_admin_api.dart';
import '../../services/realtime_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/grams_mode_switch.dart';
import '../../widgets/inventory_cards.dart';
import '../../widgets/list_filter_dropdown.dart';

/// Inventario del técnico (solo lectura): lo que hay en las bodegas de sus zonas, lo que ha llegado y en qué se gastó.
class MyInventoryScreen extends StatelessWidget {
  const MyInventoryScreen({super.key, this.api});

  final InventoryAdminApi? api;

  @override
  Widget build(BuildContext context) {
    final api = this.api ?? InventoryAdminApi(ApiClient.instance);
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerRight,
              child: GramsModeSwitch(),
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: AppColors.signalBlue,
            unselectedLabelColor: AppColors.inkSecondary,
            indicatorColor: AppColors.signalBlue,
            tabs: [
              Tab(text: 'Existencias'),
              Tab(text: 'Traspasos y ajustes'),
              Tab(text: 'Consumos'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                for (final kind in _Kind.values)
                  _ZoneList(api: api, kind: kind),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _Kind { stock, transfers, consumption }

class _ZoneList extends StatefulWidget {
  const _ZoneList({required this.api, required this.kind});
  final InventoryAdminApi api;
  final _Kind kind;

  @override
  State<_ZoneList> createState() => _ZoneListState();
}

class _ZoneListState extends State<_ZoneList>
    with AutomaticKeepAliveClientMixin {
  static const _pageSize = 20;

  List<InventoryLocation>? _locations;
  String? _locationId;
  String _search = '';
  final List<StockRow> _stock = [];
  final List<InventoryMovement> _movements = [];
  int _page = 1;
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  String? _error;
  int _request = 0;
  late final VoidCallback _unsubscribe;

  bool get _isStock => widget.kind == _Kind.stock;
  bool get _empty => _isStock ? _stock.isEmpty : _movements.isEmpty;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _unsubscribe = RealtimeService.instance.subscribe([
      'Inventory',
      'Zone',
    ], (_) => _load());
    _load();
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final locations = more && _locations != null
          ? _locations!
          : await widget.api.listMyZoneLocations();
      if (_isStock) {
        final page = more ? _page + 1 : 1;
        final result = await widget.api.listMyZoneStock(
          locationId: _locationId,
          search: _search,
          page: page,
          pageSize: _pageSize,
        );
        if (!mounted || request != _request) return;
        setState(() {
          if (!more) _stock.clear();
          _stock.addAll(result.items);
          _page = page;
          _hasMore = result.hasMore;
          _locations = locations;
          _loading = false;
        });
      } else {
        final result = await widget.api.listMyZoneMovements(
          consumption: widget.kind == _Kind.consumption,
          locationId: _locationId,
          search: _search,
          cursor: more ? _cursor : null,
          pageSize: _pageSize,
        );
        if (!mounted || request != _request) return;
        setState(() {
          if (!more) _movements.clear();
          _movements.addAll(result.items);
          _cursor = result.nextCursor;
          _hasMore = result.hasMore && result.nextCursor != null;
          _locations = locations;
          _loading = false;
        });
      }
    } catch (e, st) {
      debugPrint('MyInventoryScreen._load failed: $e\n$st');
      if (!mounted || request != _request) return;
      setState(() {
        _error = e is ApiException
            ? e.message
            : 'No se pudo cargar el inventario.';
        _loading = false;
      });
    }
  }

  String get _emptyText {
    if (_search.isNotEmpty) return 'Nada coincide con la búsqueda.';
    return switch (widget.kind) {
      _Kind.stock => 'Todavía no hay existencias en tu zona.',
      _Kind.transfers => 'Todavía no han llegado envíos a tu zona.',
      _Kind.consumption => 'Todavía no se ha gastado nada en tu zona.',
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final locations = _locations;
    final noZones = locations != null && locations.isEmpty;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          if (noZones)
            const EmptyHint(
              icon: Icons.map_outlined,
              text: 'No tienes zonas asignadas todavía. Pídele al coordinador que te asigne una.',
            )
          else ...[
            ItemSearchField(
              initialValue: _search,
              onSearch: (v) {
                _search = v.trim();
                _load();
              },
            ),
            const SizedBox(height: 12),
            if (locations != null && locations.length > 1) ...[
              ListFilterDropdown(
                label: 'Zona',
                value: _locationId,
                options: [for (final l in locations) (l.id, l.name)],
                allLabel: 'Todas mis zonas',
                onChanged: (v) {
                  _locationId = v;
                  _load();
                },
              ),
              const SizedBox(height: 8),
            ],
            if (_loading && !_empty) const LinearProgressIndicator(),
            if (_error != null) ...[
              NoteBox(
                icon: Icons.error_outline,
                color: AppColors.signalRed,
                text: _error!,
              ),
              TextButton(onPressed: _load, child: const Text('Reintentar')),
            ],
            if (_loading && _empty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_empty && _error == null)
              EmptyHint(icon: Icons.inventory_2_outlined, text: _emptyText)
            else ...[
              if (_isStock)
                for (final row in _stock) StockCard(row: row)
              else
                for (final m in _movements) MovementCard(movement: m),
              if (_hasMore)
                LoadMoreButton(
                  loading: _loading,
                  onPressed: () => _load(more: true),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
