import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/inventory_admin.dart';
import '../../state/inventory_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/grams_display.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/detail_kit.dart';
import 'inventory_item_picker.dart';
import '../../widgets/sheet_frame.dart';

/// Registrar entrada, traspasar o ajustar. Devuelve `true` si el movimiento quedó registrado.
class OperationSheet extends StatefulWidget {
  const OperationSheet({super.key, required this.kind});
  final InventoryOperation kind;

  @override
  State<OperationSheet> createState() => _OperationSheetState();
}

class _OperationSheetState extends State<OperationSheet> {
  late OperationDraft _draft;
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  InventoryItem? _item;
  String? _error;
  bool _submitting = false;

  /// Solo ajuste: si resta del saldo. El borrador guarda el delta con signo.
  bool _subtract = false;

  Map<String, int>? _balances;
  bool _balancesFailed = false;

  bool get _isTransfer => widget.kind == InventoryOperation.transfer;
  bool get _isAdjust => widget.kind == InventoryOperation.adjust;
  bool get _isEntry => widget.kind == InventoryOperation.entry;
  int? get _gramsPerBag => _item?.gramsPerBag;

  @override
  void initState() {
    super.initState();
    final state = context.read<InventoryState>();
    final initialLocation = _isEntry
        ? state.mainLocation?.id ?? ''
        : state.stockLocationId ?? '';
    _draft = OperationDraft(kind: widget.kind, locationId: initialLocation);
  }

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _update(OperationDraft draft) => setState(() {
    _draft = draft;
    _error = null;
  });

  Future<void> _loadBalances(String itemId) async {
    setState(() {
      _balances = null;
      _balancesFailed = false;
    });
    try {
      final balances = await context.read<InventoryState>().balancesOf(itemId);
      if (!mounted || _draft.itemId != itemId) return;
      setState(() => _balances = balances);
    } catch (e, st) {
      debugPrint('OperationSheet._loadBalances failed: $e\n$st');
      if (!mounted || _draft.itemId != itemId) return;
      setState(() => _balancesFailed = true);
    }
  }

  Future<void> _pickItem() async {
    final state = context.read<InventoryState>();
    final picked = await showAppSheet<InventoryItem>(
      context,
      (_) => ItemPickerSheet(state: state),
    );
    if (picked == null || !mounted) return;
    _item = picked;
    _update(_draft.copyWith(itemId: picked.id));
    await _loadBalances(picked.id);
  }

  void _setAmount(int amount) {
    _update(
      _isAdjust
          ? _draft.copyWith(delta: _subtract ? -amount : amount)
          : _draft.copyWith(quantity: amount),
    );
  }

  int get _amount => _isAdjust ? _draft.delta.abs() : _draft.quantity;

  void _step(int by) {
    final next = (_amount + by).clamp(1, inventoryMaxQuantity);
    _quantity.text = '$next';
    _setAmount(next);
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await context.read<InventoryState>().saveOperation(_draft);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<InventoryState>();
    final (icon, description) = switch (widget.kind) {
      InventoryOperation.entry => (
        Icons.add_box_outlined,
        'Suma al saldo lo que llegó por compra o devolución.',
      ),
      InventoryOperation.transfer => (
        Icons.swap_horiz,
        'Mueve existencias de una ubicación a otra.',
      ),
      InventoryOperation.adjust => (
        Icons.tune,
        'Corrige el saldo tras un conteo físico o una merma.',
      ),
    };
    return SheetForm(
      icon: icon,
      title: widget.kind.title,
      description: description,
      error: _error,
      pending: _draft.validate(),
      submitting: _submitting,
      submitLabel: switch (widget.kind) {
        InventoryOperation.entry => 'Registrar entrada',
        InventoryOperation.transfer => 'Registrar traspaso',
        InventoryOperation.adjust => 'Registrar ajuste',
      },
      onSubmit: _submit,
      children: [
        FormSection(
          icon: Icons.inventory_2_outlined,
          title: 'Ítem',
          fields: [_itemTile()],
        ),
        FormSection(
          icon: Icons.warehouse_outlined,
          title: _isTransfer ? 'Origen y destino' : 'Ubicación',
          fields: _locationFields(state),
        ),
        FormSection(
          icon: Icons.numbers,
          title: _isAdjust ? 'Ajuste' : 'Cantidad',
          fields: _quantityFields(),
        ),
        if (_item != null && _draft.locationId.isNotEmpty) _preview(state),
        FormSection(
          icon: Icons.notes,
          title: _isAdjust ? 'Motivo' : 'Notas',
          fields: [
            TextField(
              controller: _notes,
              maxLength: inventoryNotesMax,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (v) => _update(_draft.copyWith(notes: v)),
              decoration: InputDecoration(
                labelText: _isAdjust
                    ? 'Motivo (obligatorio) *'
                    : 'Notas (opcional)',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _itemTile() {
    final item = _item;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _submitting ? null : _pickItem,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.neutralSoft, width: 1.5),
        ),
        child: Row(
          children: [
            ClayIconBadge(
              icon: item == null
                  ? Icons.search
                  : inventoryCategoryIcon(item.category),
              color: AppColors.signalBlue,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item?.name ?? 'Buscar un ítem *',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    item == null
                        ? 'Toca para elegirlo del catálogo'
                        : inventoryCategoryLabel(item.category),
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.neutral),
          ],
        ),
      ),
    );
  }

  List<Widget> _locationFields(InventoryState state) {
    DropdownMenuItem<String> option(InventoryLocation l) => DropdownMenuItem(
      value: l.id,
      child: Text(l.name, overflow: TextOverflow.ellipsis),
    );
    final known = state.locations.any((l) => l.id == _draft.locationId);
    return [
      if (state.locations.isEmpty)
        NoteBox(
          icon: Icons.error_outline,
          color: AppColors.signalRed,
          text: state.locationsError ?? 'No hay ubicaciones disponibles.',
        )
      else
        DropdownButtonFormField<String>(
          initialValue: known ? _draft.locationId : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: _isTransfer ? 'Desde *' : 'Ubicación *',
          ),
          items: [for (final l in state.locations) option(l)],
          onChanged: (v) => _update(
            _draft.copyWith(
              locationId: v ?? '',
              toLocationId: v == _draft.toLocationId ? '' : null,
            ),
          ),
        ),
      if (_isTransfer) ...[
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Icon(Icons.arrow_downward, color: AppColors.signalBlue),
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('to-${_draft.locationId}-${_draft.toLocationId}'),
          initialValue: _draft.toLocationId.isEmpty
              ? null
              : _draft.toLocationId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Hacia *'),
          items: [
            for (final l in state.locations)
              if (l.id != _draft.locationId) option(l),
          ],
          onChanged: (v) => _update(_draft.copyWith(toLocationId: v ?? '')),
        ),
      ],
    ];
  }

  // Revelador: la compra se captura en bolsas (el servidor las convierte a gramos); traspasos y ajustes van en gramos.
  String get _amountLabel {
    if (_gramsPerBag == null) return 'Cantidad *';
    return _isEntry ? 'Bolsas compradas *' : 'Gramos *';
  }

  List<Widget> _quantityFields() {
    final grams = _gramsPerBag;
    return [
      if (_isAdjust) ...[
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.add),
              label: Text('Sumar'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.remove),
              label: Text('Restar'),
            ),
          ],
          selected: {_subtract},
          onSelectionChanged: (s) {
            _subtract = s.first;
            _setAmount(_amount);
          },
        ),
        const SizedBox(height: 12),
      ],
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton.filledTonal(
            tooltip: 'Uno menos',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 56),
            onPressed: _amount > 1 ? () => _step(-1) : null,
            icon: const Icon(Icons.remove),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _quantity,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onChanged: (v) => _setAmount(int.tryParse(v) ?? 0),
              decoration: InputDecoration(labelText: _amountLabel),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Uno más',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 56),
            onPressed: _amount < inventoryMaxQuantity ? () => _step(1) : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      if (grams != null && _isEntry) ...[
        const SizedBox(height: 8),
        NoteBox(
          text:
              '${_draft.quantity} bolsa(s) × $grams g = ${formatGrams(_draft.quantity * grams, grams, mode: GramsMode.grams)}',
        ),
      ],
    ];
  }

  Widget _preview(InventoryState state) {
    final balances = _balances;
    final Widget content;
    if (_balancesFailed) {
      content = Row(
        children: [
          const Expanded(
            child: Text(
              'No se pudo consultar el saldo actual.',
              style: TextStyle(color: AppColors.inkSecondary, fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: () => _loadBalances(_draft.itemId),
            child: const Text('Reintentar'),
          ),
        ],
      );
    } else if (balances == null) {
      content = const LinearProgressIndicator();
    } else {
      final change = switch (widget.kind) {
        InventoryOperation.entry => _draft.quantity * (_gramsPerBag ?? 1),
        InventoryOperation.transfer => -_draft.quantity,
        InventoryOperation.adjust => _draft.delta,
      };
      final origin = balances[_draft.locationId] ?? 0;
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _balanceRow(state, _draft.locationId, origin, origin + change),
          if (_isTransfer && _draft.toLocationId.isNotEmpty)
            _balanceRow(
              state,
              _draft.toLocationId,
              balances[_draft.toLocationId] ?? 0,
              (balances[_draft.toLocationId] ?? 0) + _draft.quantity,
            ),
          if (origin + change < 0)
            const NoteBox(
              icon: Icons.warning_amber,
              color: AppColors.signalRed,
              text: 'El saldo no alcanza: el inventario no puede quedar en negativo.',
            ),
        ],
      );
    }
    return FormSection(
      icon: Icons.query_stats,
      title: 'Cómo queda el saldo',
      fields: [content],
    );
  }

  Widget _balanceRow(
    InventoryState state,
    String locationId,
    int before,
    int after,
  ) {
    var name = '';
    for (final l in state.locations) {
      if (l.id == locationId) name = l.name;
    }
    const number = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: const TextStyle(color: AppColors.inkSecondary, fontSize: 12),
          ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                formatQuantity(before, _gramsPerBag),
                style: number.merge(AppTextStyles.tabularNumber),
              ),
              const Icon(
                Icons.arrow_forward,
                size: 18,
                color: AppColors.neutral,
              ),
              Text(
                formatQuantity(after, _gramsPerBag),
                style: number
                    .copyWith(
                      color: after < 0
                          ? AppColors.signalRed
                          : AppColors.signalBlue,
                    )
                    .merge(AppTextStyles.tabularNumber),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
