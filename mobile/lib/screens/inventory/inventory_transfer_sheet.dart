import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/inventory_admin.dart';
import '../../state/inventory_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/grams_display.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/sheet_frame.dart';

/// Traspaso de varios ítems a la vez: se elige origen y destino y se anota cuánto va de cada cosa que hay en el
/// origen. Devuelve `true` si el envío quedó registrado.
class TransferSheet extends StatefulWidget {
  const TransferSheet({super.key, required this.state});
  final InventoryState state;

  @override
  State<TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<TransferSheet> {
  late String _from =
      widget.state.stockLocationId ?? widget.state.mainLocation?.id ?? '';
  String _to = '';
  final _notes = TextEditingController();
  final _search = TextEditingController();

  /// Cantidad escrita por ítem; se conserva aunque el buscador oculte la fila.
  final Map<String, TextEditingController> _quantities = {};

  List<StockRow>? _rows;
  bool _loadFailed = false;
  int _request = 0;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadOrigin();
  }

  @override
  void dispose() {
    _notes.dispose();
    _search.dispose();
    for (final c in _quantities.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOrigin() async {
    final request = ++_request;
    for (final c in _quantities.values) {
      c.clear();
    }
    setState(() {
      _rows = null;
      _loadFailed = false;
    });
    if (_from.isEmpty) return;
    try {
      final rows = await widget.state.stockAt(_from);
      if (!mounted || request != _request) return;
      setState(() => _rows = rows);
    } catch (e, st) {
      debugPrint('TransferSheet._loadOrigin failed: $e\n$st');
      if (!mounted || request != _request) return;
      setState(() => _loadFailed = true);
    }
  }

  TextEditingController _controller(String itemId) =>
      _quantities.putIfAbsent(itemId, TextEditingController.new);

  int _quantityOf(String itemId) =>
      int.tryParse(_quantities[itemId]?.text ?? '') ?? 0;

  TransferDraft get _draft => TransferDraft(
    fromLocationId: _from,
    toLocationId: _to,
    notes: _notes.text,
    quantities: {
      for (final row in _rows ?? const <StockRow>[])
        if (_quantityOf(row.itemId) > 0) row.itemId: _quantityOf(row.itemId),
    },
  );

  String? get _pending {
    for (final row in _rows ?? const <StockRow>[]) {
      if (_quantityOf(row.itemId) > row.quantity) {
        return '${row.itemName}: solo hay ${formatQuantity(row.quantity, row.gramsPerBag)}.';
      }
    }
    return _draft.validate();
  }

  void _changed() => setState(() => _error = null);

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.state.saveTransfer(_draft);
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
    final locations = widget.state.locations;
    DropdownMenuItem<String> option(InventoryLocation l) => DropdownMenuItem(
      value: l.id,
      child: Text(l.name, overflow: TextOverflow.ellipsis),
    );
    final count = _draft.quantities.length;
    return SheetForm(
      icon: Icons.swap_horiz,
      title: 'Traspasar entre ubicaciones',
      description: 'Anota la cantidad en todo lo que quieras enviar.',
      error: _error,
      pending: _pending,
      submitting: _submitting,
      submitLabel: count == 0
          ? 'Enviar'
          : 'Enviar $count ${count == 1 ? 'ítem' : 'ítems'}',
      onSubmit: _submit,
      children: [
        FormSection(
          icon: Icons.warehouse_outlined,
          title: 'Origen y destino',
          fields: [
            DropdownButtonFormField<String>(
              initialValue: locations.any((l) => l.id == _from) ? _from : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Desde *'),
              items: [for (final l in locations) option(l)],
              onChanged: (v) {
                _from = v ?? '';
                if (_to == _from) _to = '';
                _loadOrigin();
              },
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Icon(Icons.arrow_downward, color: AppColors.signalBlue),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('to-$_from'),
              initialValue: _to.isEmpty ? null : _to,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Hacia *'),
              items: [
                for (final l in locations)
                  if (l.id != _from) option(l),
              ],
              onChanged: (v) {
                _to = v ?? '';
                _changed();
              },
            ),
          ],
        ),
        FormSection(
          icon: Icons.inventory_2_outlined,
          title: 'Qué se envía',
          fields: _itemFields(),
        ),
        FormSection(
          icon: Icons.notes,
          title: 'Notas',
          fields: [
            TextField(
              controller: _notes,
              maxLength: inventoryNotesMax,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => _changed(),
              decoration: const InputDecoration(labelText: 'Notas (opcional)'),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _itemFields() {
    final rows = _rows;
    if (_from.isEmpty) return const [Text('Elige de dónde sale.')];
    if (_loadFailed) {
      return [
        const NoteBox(
          icon: Icons.error_outline,
          color: AppColors.signalRed,
          text: 'No se pudo consultar el origen.',
        ),
        TextButton(onPressed: _loadOrigin, child: const Text('Reintentar')),
      ];
    }
    if (rows == null) return const [LinearProgressIndicator()];
    if (rows.isEmpty) {
      return const [
        EmptyHint(
          icon: Icons.inventory_2_outlined,
          text: 'No hay existencias en el origen.',
        ),
      ];
    }
    final term = _search.text.trim().toLowerCase();
    final visible = [
      for (final r in rows)
        if (r.itemName.toLowerCase().contains(term)) r,
    ];
    return [
      TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          labelText: 'Buscar ítem',
          prefixIcon: Icon(Icons.search),
        ),
      ),
      const SizedBox(height: 8),
      if (visible.isEmpty)
        const Text(
          'Nada coincide con la búsqueda.',
          style: TextStyle(color: AppColors.inkSecondary),
        ),
      for (final row in visible) _line(row),
    ];
  }

  Widget _line(StockRow row) {
    final exceeds = _quantityOf(row.itemId) > row.quantity;
    return Padding(
      key: ValueKey('line-${row.itemId}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.itemName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'Hay ${formatQuantity(row.quantity, row.gramsPerBag)}',
                  style: TextStyle(
                    color: exceeds
                        ? AppColors.signalRed
                        : AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: TextField(
              controller: _controller(row.itemId),
              enabled: !_submitting,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onChanged: (_) => _changed(),
              decoration: InputDecoration(
                labelText: row.gramsPerBag == null ? 'Cant.' : 'Gramos',
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
