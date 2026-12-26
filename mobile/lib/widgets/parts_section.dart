import 'package:flutter/material.dart';

import '../models/inventory.dart';
import '../models/service_ticket.dart';
import '../services/api_client.dart';
import '../services/inventory_api.dart';
import '../services/realtime_service.dart';
import '../theme/app_theme.dart';
import '../utils/grams_display.dart';
import 'grams_mode_switch.dart';
import 'part_picker_sheet.dart';
import 'part_request_button.dart';
import 'quantity_stepper.dart';

/// Sección "Piezas cambiadas" del check-out de tickets y órdenes. Con [loadKit] (orden que incluye consumibles)
/// carga el kit base del equipo como checklist, marcado lo que tiene saldo; siempre ofrece "Agregar repuesto". Lo
/// sin saldo en la zona no se puede marcar ni agregar. Lo que el técnico deja marcado queda en [selection].
class PartsSection extends StatefulWidget {
  const PartsSection({
    super.key,
    required this.selection,
    required this.api,
    required this.assetId,
    this.clientLocationId,
    required this.loadKit,
    this.requiredParts = const [],
  });

  /// Piezas obligatorias del ticket (solo al resolver): quedan marcadas y bloqueadas.
  final List<RequiredPart> requiredParts;

  final PartsSelection selection;
  final InventoryApi api;
  final String? assetId;
  // Respaldo cuando no hay assetId (ticket de equipo no catalogado): resuelve el saldo por la zona de
  // la sede del ticket en vez de caer directo a la bodega principal — ver InventoryConsumptionService.
  // ResolveSourceAsync, backend.
  final String? clientLocationId;
  final bool loadKit;

  @override
  State<PartsSection> createState() => _PartsSectionState();
}

class _PartsSectionState extends State<PartsSection> {
  bool _loading = false;
  String? _error;
  // Derivado del kit una sola vez (no por render).
  Map<String, List<VisitKitItem>> _groups = {};
  // Aviso propio: un SnackBar quedaría tapado por la hoja del check-out.
  String? _notice;
  int _refreshId = 0;
  late final VoidCallback _unsubscribe;

  @override
  void initState() {
    super.initState();
    if (widget.loadKit) _loadKit();
    // Después del primer build: marcar las obligatorias avisa a la hoja del check-out, que no puede reconstruirse a media construcción.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyRequired();
    });
    // Una reposición o un consumo desde otro dispositivo actualiza los saldos.
    _unsubscribe = RealtimeService.instance.subscribe([
      'Inventory',
    ], (_) => _refreshStock());
  }

  @override
  void didUpdateWidget(covariant PartsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    String key(List<RequiredPart> l) =>
        l.map((r) => '${r.itemId}:${r.quantity}').join(',');
    if (key(oldWidget.requiredParts) != key(widget.requiredParts)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyRequired();
      });
    }
  }

  Future<void> _applyRequired() async {
    final missing = widget.selection.setRequired(widget.requiredParts);
    for (final r in missing) {
      PartOption? option;
      try {
        final page = await widget.api.searchParts(
          assetId: widget.assetId,
          clientLocationId: widget.clientLocationId,
          search: r.itemName,
          pageSize: 100,
        );
        for (final o in page.items) {
          if (o.itemId == r.itemId) option = o;
        }
      } catch (e, st) {
        debugPrint('PartsSection._applyRequired failed: $e\n$st');
      }
      if (!mounted) return;
      widget.selection.addRequiredExtra(r, option);
    }
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  Future<void> _refreshStock() async {
    final id = ++_refreshId;
    setState(() => _notice = null);
    try {
      if (widget.loadKit && widget.selection.kit != null) {
        final kit = await widget.api.getKit(
          widget.assetId,
          clientLocationId: widget.clientLocationId,
        );
        if (!mounted || id != _refreshId) return;
        _groups = kit.itemsByGroup;
        widget.selection.refreshKit(kit);
      }
      for (final extra in widget.selection.extras) {
        final page = await widget.api.searchParts(
          assetId: widget.assetId,
          clientLocationId: widget.clientLocationId,
          search: extra.name,
          pageSize: 100,
        );
        if (!mounted || id != _refreshId) return;
        for (final option in page.items) {
          if (option.itemId == extra.itemId) {
            widget.selection.updateExtra(option);
          }
        }
      }
    } catch (e, st) {
      debugPrint('PartsSection._refreshStock failed: $e\n$st');
      if (!mounted || id != _refreshId) return;
      setState(
        () => _notice = e is ApiException
            ? e.message
            : 'No se pudo actualizar el stock.',
      );
    }
  }

  Future<void> _loadKit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kit = await widget.api.getKit(
        widget.assetId,
        clientLocationId: widget.clientLocationId,
      );
      if (!mounted) return;
      widget.selection.setKit(kit);
      widget.selection.setRequired(widget.requiredParts);
      setState(() {
        _groups = kit.itemsByGroup;
        _loading = false;
      });
    } catch (e, st) {
      debugPrint('PartsSection._loadKit failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = e is ApiException
            ? e.message
            : 'No se pudo cargar el kit de piezas.';
        _loading = false;
      });
    }
  }

  Future<void> _addPart() async {
    final option = await PartPickerSheet.show(
      context,
      api: widget.api,
      assetId: widget.assetId,
      clientLocationId: widget.clientLocationId,
      onRequested: widget.selection.markRequested,
    );
    if (option == null || !mounted) return;
    final added = widget.selection.addExtra(option);
    setState(
      () => _notice = added
          ? null
          : 'No hay más stock de ${option.name} para agregar.',
    );
  }

  Widget _requestButton(
    String itemId, {
    required bool canRequest,
    required bool requested,
  }) => PartRequestButton(
    key: ValueKey('request-$itemId'),
    api: widget.api,
    itemId: itemId,
    assetId: widget.assetId,
    clientLocationId: widget.clientLocationId,
    canRequest: canRequest,
    requested: requested || widget.selection.wasRequested(itemId),
    onRequested: () {
      if (mounted) widget.selection.markRequested(itemId);
    },
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.selection,
      builder: (context, _) {
        final selection = widget.selection;
        final kit = selection.kit;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 24, color: AppColors.neutralSoft),
            const Text(
              'Piezas cambiadas',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            if (widget.loadKit) ...[
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: AppColors.signalRed,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadKit,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              if (kit != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Se descuenta de: ${kit.locationName}'
                    '${kit.usesMainWarehouse ? ' (el municipio del equipo no tiene zona: bodega principal)' : ''}',
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                if (kit.items.any((i) => i.isRevealer))
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: GramsModeSwitch(),
                    ),
                  ),
                if (kit.items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Este modelo no tiene kit base definido.',
                      style: TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                for (final group in _groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      group.key.isEmpty ? 'Otras piezas' : group.key,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: 0.4,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ),
                  for (final item in group.value) _kitRow(selection, item),
                ],
              ],
            ],
            if (selection.extras.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Repuestos agregados',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    letterSpacing: 0.4,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ),
              for (final extra in selection.extras) _extraRow(selection, extra),
            ],
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _notice!,
                  style: const TextStyle(
                    color: AppColors.signalRed,
                    fontSize: 12,
                  ),
                ),
              ),
            if (selection.shortages.isNotEmpty ||
                (kit?.items.any((i) => !selection.canCheck(i)) ?? false))
              TextButton.icon(
                onPressed: _refreshStock,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Actualizar stock'),
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _addPart,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Agregar repuesto'),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _requiredBadge() => const Text(
    'Obligatoria: la definió el coordinador',
    style: TextStyle(
      color: AppColors.inkSecondary,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _stockLabel(int stock, {required bool short, int? gramsPerBag}) =>
      ValueListenableBuilder<GramsMode>(
        valueListenable: gramsMode,
        builder: (context, mode, child) => Text(
          'Stock: ${formatQuantity(stock, gramsPerBag)}',
          style: AppTextStyles.tabularNumber.copyWith(
            fontSize: 12,
            fontWeight: short ? FontWeight.w700 : FontWeight.w400,
            color: short ? AppColors.signalRed : AppColors.inkSecondary,
          ),
        ),
      );

  Widget _kitRow(PartsSelection selection, VisitKitItem item) {
    final checked = selection.isChecked(item.itemId);
    final short = selection.kitItemShort(item);
    // Desmarcar siempre se puede (así se destraba el check-out); marcar solo con saldo.
    final required = selection.requiredOf(item.itemId);
    final enabled = required == 0 && (checked || selection.canCheck(item));
    final hint = short
        ? 'Stock insuficiente: ${item.isRevealer ? 'quita la pieza' : 'baja la cantidad o quita la pieza'}'
        : enabled
        ? null
        : item.stock <= 0
        ? 'Sin stock'
        : 'Stock insuficiente';
    return Row(
      children: [
        Checkbox(
          value: checked,
          visualDensity: VisualDensity.compact,
          onChanged: enabled
              ? (v) => selection.toggle(item.itemId, v ?? false)
              : null,
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled
                ? () => selection.toggle(item.itemId, !checked)
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.itemName),
                if (required > 0) _requiredBadge(),
                _stockLabel(
                  item.stock,
                  short: short || !enabled,
                  gramsPerBag: item.gramsPerBag,
                ),
                if (hint != null)
                  Text(
                    hint,
                    style: const TextStyle(
                      color: AppColors.signalRed,
                      fontSize: 11,
                    ),
                  )
                else if (!item.isRevealer && item.stock < item.quantity)
                  Text(
                    'El kit pide ${item.quantity}',
                    style: const TextStyle(
                      color: AppColors.signalRed,
                      fontSize: 11,
                    ),
                  ),
                _requestButton(
                  item.itemId,
                  canRequest: item.canRequest,
                  requested: item.requested,
                ),
              ],
            ),
          ),
        ),
        if (checked && item.isRevealer)
          // El gramaje del revelador lo fija el kit del modelo: el técnico no lo ajusta.
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              formatGrams(
                selection.quantityOf(item.itemId),
                item.gramsPerBag,
                mode: GramsMode.grams,
              ),
              style: AppTextStyles.tabularNumber.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        else if (checked)
          QuantityStepper(
            value: selection.quantityOf(item.itemId),
            min: required > 0 ? required : 1,
            max: selection
                .maxKitQuantity(item)
                .clamp(required > 0 ? required : 0, 999),
            onChanged: (q) => selection.setQuantity(item.itemId, q),
          ),
      ],
    );
  }

  Widget _extraRow(PartsSelection selection, ExtraPart extra) {
    final short = extra.stock < selection.totalOf(extra.itemId);
    return Row(
      children: [
        if (extra.requiredQty > 0)
          const SizedBox(
            width: 40,
            height: 40,
            child: Icon(Icons.lock_outline, size: 18),
          )
        else
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Quitar',
            onPressed: () => selection.removeExtra(extra.itemId),
            icon: const Icon(Icons.close, size: 20),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(extra.name),
              if (extra.requiredQty > 0) _requiredBadge(),
              _stockLabel(extra.stock, short: short),
              if (short)
                const Text(
                  'Stock insuficiente: baja la cantidad o quita la pieza',
                  style: TextStyle(color: AppColors.signalRed, fontSize: 11),
                ),
              _requestButton(
                extra.itemId,
                canRequest: extra.canRequest,
                requested: extra.requested,
              ),
            ],
          ),
        ),
        QuantityStepper(
          value: extra.quantity,
          min: extra.requiredQty > 0 ? extra.requiredQty : 1,
          max: selection
              .maxExtraQuantity(extra)
              .clamp(extra.requiredQty > 0 ? extra.requiredQty : 0, 999),
          onChanged: (q) => selection.setExtraQuantity(extra.itemId, q),
        ),
      ],
    );
  }
}
