import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/city.dart';
import '../../models/inventory_admin.dart';
import '../../models/role_names.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';
import '../../state/inventory_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/date_only.dart';
import '../../utils/grams_display.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/department_city_picker.dart';
import '../../widgets/grams_mode_switch.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/asset_model_filter.dart';
import '../../widgets/detail_kit.dart';
import 'inventory_item_sheet.dart';
import 'inventory_operation_sheet.dart';
import '../../widgets/sheet_frame.dart';

/// Inventario (espejo de InventoryView.vue): existencias, movimientos, catálogo y ubicaciones. Staff; la sede
/// principal solo la edita el Administrador. Sin precios (decisión de producto).
class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => InventoryState(ApiClient.instance)..loadAll(),
      child: const _InventoryBody(),
    );
  }
}

void _snack(
  BuildContext context,
  String message, [
  AppMessageType type = AppMessageType.success,
]) {
  ScaffoldMessenger.of(context).showSnackBar(appSnackBar(message, type: type));
}

class _InventoryBody extends StatefulWidget {
  const _InventoryBody();

  @override
  State<_InventoryBody> createState() => _InventoryBodyState();
}

class _InventoryBodyState extends State<_InventoryBody>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerRight,
            child: GramsModeSwitch(),
          ),
        ),
        TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: AppColors.signalBlue,
          unselectedLabelColor: AppColors.inkSecondary,
          indicatorColor: AppColors.signalBlue,
          tabs: const [
            Tab(text: 'Existencias'),
            Tab(text: 'Movimientos'),
            Tab(text: 'Catálogo'),
            Tab(text: 'Ubicaciones'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: const [
              _StockTab(),
              _MovementsTab(),
              _CatalogTab(),
              _LocationsTab(),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Piezas comunes ─────────────────────────────────────────────────────────────────────────────────

const _listPadding = EdgeInsets.fromLTRB(16, 12, 16, 32);

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: NoteBox(
      icon: Icons.error_outline,
      color: AppColors.signalRed,
      text: message,
    ),
  );
}

class _EmptyText extends StatelessWidget {
  const _EmptyText(this.message, {this.icon = Icons.inventory_2_outlined});
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: EmptyHint(icon: icon, text: message),
  );
}

class _LoadMoreButton extends StatelessWidget {
  const _LoadMoreButton({required this.loading, required this.onPressed});
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Center(
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        child: loading
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Cargar más'),
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: AppTextStyles.tabularNumber.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
    ),
  );
}

List<(String, String)> _locationOptions(InventoryState state) => [
  for (final l in state.locations) (l.id, l.name),
];

List<(String, String)> get _categoryOptions => [
  for (final e in inventoryCategories.entries) (e.key, e.value),
];

// ── Existencias ────────────────────────────────────────────────────────────────────────────────────

class _StockTab extends StatelessWidget {
  const _StockTab();

  Future<void> _operate(
    BuildContext context,
    InventoryState state,
    InventoryOperation kind,
  ) async {
    final ok = await showAppSheet<bool>(
      context,
      (_) => ChangeNotifierProvider.value(
        value: state,
        child: OperationSheet(kind: kind),
      ),
    );
    if (ok == true && context.mounted) {
      _snack(context, 'Movimiento registrado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<InventoryState>();
    return RefreshIndicator(
      onRefresh: () => state.loadStock(silent: true),
      child: ListView(
        padding: _listPadding,
        children: [
          ActionBar(
            actions: [
              HeroAction(
                icon: Icons.add_box_outlined,
                label: 'Registrar entrada',
                primary: true,
                onTap: () => _operate(context, state, InventoryOperation.entry),
              ),
              HeroAction(
                icon: Icons.swap_horiz,
                label: 'Traspasar',
                onTap: () =>
                    _operate(context, state, InventoryOperation.transfer),
              ),
              HeroAction(
                icon: Icons.tune,
                label: 'Ajustar',
                onTap: () =>
                    _operate(context, state, InventoryOperation.adjust),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ListFilterDropdown(
                label: 'Ubicación',
                value: state.stockLocationId,
                options: _locationOptions(state),
                allLabel: 'Todas',
                onChanged: (v) => state.setStockFilter(locationId: v),
              ),
              ListFilterDropdown(
                label: 'Categoría',
                value: state.stockCategory,
                options: _categoryOptions,
                allLabel: 'Todas',
                onChanged: (v) => state.setStockFilter(category: v),
              ),
              ClayChoiceChip(
                label: const Text('Solo stock bajo'),
                selected: state.stockOnlyLow,
                onSelected: (v) => state.setStockFilter(onlyLow: v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AssetModelFilter(
            models: state.models,
            brandId: state.stockBrandId,
            modelId: state.stockModelId,
            onBrandChanged: state.setStockBrand,
            onModelChanged: state.setStockModel,
            error: state.modelsError,
            onRetry: state.loadModels,
          ),
          const SizedBox(height: 8),
          if (state.stockLoading && state.stock.isNotEmpty)
            const LinearProgressIndicator(),
          if (state.stockError != null && state.stock.isNotEmpty)
            _ErrorText(state.stockError!),
          if (state.stockLoading && state.stock.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.stockError != null && state.stock.isEmpty)
            _ErrorText(state.stockError!)
          else if (state.stock.isEmpty)
            _EmptyText(
              state.stockModelId != null
                  ? 'No hay existencias compatibles con ese modelo.'
                  : state.stockLocationId != null ||
                        state.stockCategory != null ||
                        state.stockOnlyLow
                  ? 'Nada coincide con los filtros.'
                  : 'Sin existencias registradas todavía. Registra una entrada para empezar.',
            )
          else ...[
            for (final row in state.stock) _StockCard(row: row),
            if (state.stockHasMore)
              _LoadMoreButton(
                loading: state.stockLoadingMore,
                onPressed: () => state.loadStock(more: true),
              ),
          ],
        ],
      ),
    );
  }
}

class _StockCard extends StatelessWidget {
  const _StockCard({required this.row});
  final StockRow row;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GramsMode>(
    valueListenable: gramsMode,
    builder: (context, mode, child) => _content(context),
  );

  Widget _content(BuildContext context) {
    final color = row.isLow ? AppColors.signalRed : AppColors.signalBlue;
    // La barra llega a la mitad en el mínimo: por debajo se ve corta de inmediato.
    final level = row.minimumStock > 0
        ? (row.quantity / (row.minimumStock * 2)).clamp(0.0, 1.0).toDouble()
        : null;
    return ClayCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: inventoryCategoryIcon(row.category),
                color: color,
                size: 42,
                iconSize: 21,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.itemName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${inventoryCategoryLabel(row.category)} · ${row.locationName}',
                      style: const TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: _Pill(
                  formatQuantity(row.quantity, row.gramsPerBag),
                  color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (level != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: level,
                minHeight: 7,
                color: color,
                backgroundColor: AppColors.neutralSoft,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  'Mínimo: ${formatQuantity(row.minimumStock, row.gramsPerBag)}',
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
              if (row.isLow)
                Text(
                  row.isNegative ? 'Stock negativo' : 'Stock bajo',
                  style: const TextStyle(
                    color: AppColors.signalRed,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Movimientos ────────────────────────────────────────────────────────────────────────────────────

class _MovementsTab extends StatelessWidget {
  const _MovementsTab();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<InventoryState>();
    return RefreshIndicator(
      onRefresh: () => state.loadMovements(silent: true),
      child: ListView(
        padding: _listPadding,
        children: [
          ListFilterDropdown(
            label: 'Ubicación',
            value: state.movementsLocationId,
            options: _locationOptions(state),
            allLabel: 'Todas',
            onChanged: state.setMovementsLocation,
          ),
          const SizedBox(height: 8),
          if (state.movementsLoading && state.movements.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.movementsError != null && state.movements.isEmpty)
            _ErrorText(state.movementsError!)
          else if (state.movements.isEmpty)
            const _EmptyText('Sin movimientos.', icon: Icons.swap_vert)
          else ...[
            for (final m in state.movements) _MovementCard(movement: m),
            if (state.movementsHasMore)
              _LoadMoreButton(
                loading: state.movementsLoadingMore,
                onPressed: () => state.loadMovements(more: true),
              ),
          ],
        ],
      ),
    );
  }
}

class _MovementCard extends StatelessWidget {
  const _MovementCard({required this.movement});
  final InventoryMovement movement;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GramsMode>(
    valueListenable: gramsMode,
    builder: (context, mode, child) => _content(context),
  );

  Widget _content(BuildContext context) {
    final negative = movement.delta < 0;
    final color = negative ? AppColors.signalRed : AppColors.signalBlue;
    final who = movement.createdByUserName;
    final notes = movement.notes;
    return ClayCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClayIconBadge(
            icon: negative ? Icons.arrow_downward : Icons.arrow_upward,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  movement.itemName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${movement.typeLabel} · ${movement.locationName}',
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
                if (who != null && who.isNotEmpty)
                  Text(
                    'Registró: $who',
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                if (notes != null && notes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(notes, style: const TextStyle(fontSize: 12)),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    formatDateTimeShort(movement.occurredAt),
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: Text(
              movement.signedQuantity,
              textAlign: TextAlign.end,
              style: AppTextStyles.tabularNumber.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Catálogo ───────────────────────────────────────────────────────────────────────────────────────

class _CatalogTab extends StatefulWidget {
  const _CatalogTab();

  @override
  State<_CatalogTab> createState() => _CatalogTabState();
}

class _CatalogTabState extends State<_CatalogTab>
    with AutomaticKeepAliveClientMixin {
  static const _debounce = Duration(milliseconds: 350);
  final _search = TextEditingController();
  Timer? _timer;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(InventoryState state, String value) {
    _timer?.cancel();
    _timer = Timer(_debounce, () => state.setItemFilter(search: value));
  }

  Future<void> _edit(
    BuildContext context,
    InventoryState state,
    InventoryItem? item,
  ) async {
    final ok = await showAppSheet<bool>(
      context,
      (_) => ChangeNotifierProvider.value(
        value: state,
        child: ItemSheet(item: item),
      ),
    );
    if (ok == true && context.mounted) _snack(context, 'Ítem guardado.');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = context.watch<InventoryState>();
    return RefreshIndicator(
      onRefresh: () => state.loadItems(silent: true),
      child: ListView(
        padding: _listPadding,
        children: [
          TextField(
            controller: _search,
            onChanged: (v) => _onSearch(state, v),
            decoration: InputDecoration(
              labelText: 'Buscar ítem',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Limpiar',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();
                        _timer?.cancel();
                        state.setItemFilter(search: '');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ListFilterDropdown(
                label: 'Categoría',
                value: state.itemCategory,
                options: _categoryOptions,
                allLabel: 'Todas',
                onChanged: (v) => state.setItemFilter(category: v),
              ),
              FilledButton.icon(
                onPressed: () => _edit(context, state, null),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nuevo ítem'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AssetModelFilter(
            models: state.models,
            brandId: state.itemBrandId,
            modelId: state.itemModelId,
            onBrandChanged: state.setItemBrand,
            onModelChanged: state.setItemModel,
            error: state.modelsError,
            onRetry: state.loadModels,
          ),
          const SizedBox(height: 8),
          if (state.itemsLoading && state.items.isNotEmpty)
            const LinearProgressIndicator(),
          if (state.itemsError != null && state.items.isNotEmpty)
            _ErrorText(state.itemsError!),
          if (state.itemsLoading && state.items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.itemsError != null && state.items.isEmpty)
            _ErrorText(state.itemsError!)
          else if (state.items.isEmpty)
            _EmptyText(
              state.itemModelId != null
                  ? 'No hay ítems compatibles con ese modelo.'
                  : state.itemSearch.isNotEmpty || state.itemCategory != null
                  ? 'Nada coincide con los filtros.'
                  : 'El catálogo está vacío.',
            )
          else ...[
            for (final item in state.items)
              _ItemCard(item: item, onTap: () => _edit(context, state, item)),
            if (state.itemsHasMore)
              _LoadMoreButton(
                loading: state.itemsLoadingMore,
                onPressed: () => state.loadItems(more: true),
              ),
          ],
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, required this.onTap});
  final InventoryItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<GramsMode>(
    valueListenable: gramsMode,
    builder: (context, mode, child) => _content(context),
  );

  Widget _content(BuildContext context) {
    final unit = item.unit;
    return ClayCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          ClayIconBadge(
            icon: inventoryCategoryIcon(item.category),
            color: item.isActive ? AppColors.signalBlue : AppColors.neutral,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${inventoryCategoryLabel(item.category)}'
                  '${unit != null && unit.isNotEmpty ? ' · $unit' : ''}'
                  '${item.gramsPerBag != null ? ' · Bolsa: ${item.gramsPerBag} g' : ''}'
                  ' · Mínimo: ${formatQuantity(item.minimumStock, item.gramsPerBag)}',
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
                Text(
                  item.needsCompatibility
                      ? 'Compatibilidad: sin configurar'
                      : item.isUniversal
                      ? 'Compatibilidad: cualquier equipo'
                      : item.compatibleModelIds.isNotEmpty
                      ? 'Compatibilidad: ${item.compatibleModelIds.length} modelo(s)'
                      : 'Compatibilidad: por kit base',
                  style: TextStyle(
                    color: item.needsCompatibility
                        ? AppColors.signalRed
                        : AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _Pill(
            item.isActive ? 'Activo' : 'Inactivo',
            item.isActive ? AppColors.signalBlue : AppColors.neutral,
          ),
          const Icon(Icons.edit_outlined, size: 18, color: AppColors.neutral),
        ],
      ),
    );
  }
}

// ── Ubicaciones ────────────────────────────────────────────────────────────────────────────────────

class _LocationsTab extends StatelessWidget {
  const _LocationsTab();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<InventoryState>();
    final isAdmin = context.watch<AuthState>().hasRole(RoleNames.administrador);
    final main = state.mainLocation;
    return RefreshIndicator(
      onRefresh: () => state.loadLocations(),
      child: ListView(
        padding: _listPadding,
        children: [
          if (state.locationsError != null && state.locations.isEmpty)
            _ErrorText(state.locationsError!)
          else ...[
            if (main != null)
              _MainLocationCard(
                location: main,
                cities: state.cities,
                editable: isAdmin,
              )
            else
              const _EmptyText(
                'Todavía no hay sede principal.',
                icon: Icons.warehouse_outlined,
              ),
            SectionHeader(
              icon: Icons.map_outlined,
              title: 'Inventario por zona',
              count: state.zoneLocations.length,
            ),
            const NoteBox(
              text: 'Cada zona tiene su inventario, creado con la zona. Se gestiona desde la sección Zonas.',
            ),
            const SizedBox(height: 8),
            if (state.zoneLocations.isEmpty)
              const _EmptyText(
                'Todavía no hay zonas.',
                icon: Icons.map_outlined,
              )
            else
              for (final z in state.zoneLocations)
                ClayCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const ClayIconBadge(
                        icon: Icons.map_outlined,
                        color: AppColors.signalBlue,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          z.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class _MainLocationCard extends StatefulWidget {
  const _MainLocationCard({
    required this.location,
    required this.cities,
    required this.editable,
  });

  final InventoryLocation location;
  final List<City> cities;
  final bool editable;

  @override
  State<_MainLocationCard> createState() => _MainLocationCardState();
}

class _MainLocationCardState extends State<_MainLocationCard> {
  late final TextEditingController _name;
  late final TextEditingController _address;
  String? _cityId;
  bool _dirty = false;
  int _pickerKey = 0;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.location.name);
    _address = TextEditingController(text: widget.location.address ?? '');
    _cityId = widget.location.cityId;
  }

  @override
  void didUpdateWidget(covariant _MainLocationCard old) {
    super.didUpdateWidget(old);
    final a = old.location;
    final b = widget.location;
    final changed =
        a.name != b.name || a.address != b.address || a.cityId != b.cityId;
    // Un cambio hecho por otro usuario se refleja solo si no estoy editando.
    if (changed && !_dirty) _reset();
    if (old.cities.length != widget.cities.length && !_dirty) _pickerKey++;
  }

  void _reset() {
    _name.text = widget.location.name;
    _address.text = widget.location.address ?? '';
    _cityId = widget.location.cityId;
    _pickerKey++;
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  MainLocationDraft get _draft => MainLocationDraft(
    name: _name.text,
    address: _address.text,
    cityId: _cityId,
  );

  Future<void> _save(InventoryState state) async {
    final error = await state.saveMainLocation(_draft);
    if (!mounted) return;
    if (error == null) {
      setState(() => _dirty = false);
      _snack(context, 'Sede principal actualizada.');
    } else {
      _snack(context, error, AppMessageType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<InventoryState>();
    final busy = context.select<InventoryState, bool>((s) => s.busy);
    final cities = state.cities;
    final currentCityName = widget.location.cityName;
    String? department;
    for (final c in cities) {
      if (c.id == _cityId) department = c.stateOrProvince;
    }
    return ClaySurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              ClayIconBadge(
                icon: Icons.warehouse_outlined,
                color: AppColors.signalBlue,
                size: 42,
                iconSize: 21,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Sede principal y bodega principal',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!widget.editable) ...[
            _ReadOnlyLine('Nombre', widget.location.name),
            _ReadOnlyLine('Dirección', widget.location.address ?? '—'),
            _ReadOnlyLine('Municipio', currentCityName ?? '—'),
            const SizedBox(height: 8),
            const Text(
              'Solo el Administrador puede cambiar la sede principal.',
              style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
            ),
          ] else ...[
            TextField(
              controller: _name,
              maxLength: inventoryLocationNameMax,
              onChanged: (_) => setState(() => _dirty = true),
              decoration: const InputDecoration(labelText: 'Nombre *'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _address,
              maxLength: inventoryLocationAddressMax,
              onChanged: (_) => setState(() => _dirty = true),
              decoration: const InputDecoration(labelText: 'Dirección'),
            ),
            const SizedBox(height: 8),
            if (cities.isEmpty)
              const Text(
                'Cargando municipios…',
                style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
              )
            else
              DepartmentCityPicker(
                key: ValueKey(_pickerKey),
                cities: cities,
                initialDepartmentName: department,
                initialCityId: _cityId,
                departmentLabel: 'Departamento',
                cityLabel: 'Municipio',
                onChanged: (dept, cityId) => setState(() {
                  _cityId = cityId;
                  _dirty = true;
                }),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy || _draft.validate() != null
                  ? null
                  : () => _save(state),
              child: busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Guardar'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReadOnlyLine extends StatelessWidget {
  const _ReadOnlyLine(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => FactRow(
    icon: switch (label) {
      'Dirección' => Icons.place_outlined,
      'Municipio' => Icons.location_city_outlined,
      _ => Icons.badge_outlined,
    },
    label: label,
    value: value,
  );
}
