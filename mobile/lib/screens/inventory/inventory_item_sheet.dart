import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/inventory_admin.dart';
import '../../state/inventory_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/sheet_frame.dart';

/// Alta y edición de un ítem del catálogo. Devuelve `true` si quedó guardado.
class ItemSheet extends StatefulWidget {
  const ItemSheet({super.key, this.item});
  final InventoryItem? item;

  @override
  State<ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<ItemSheet> {
  late ItemDraft _draft;
  late final TextEditingController _name;
  late final TextEditingController _unit;
  late final TextEditingController _grams;
  late final TextEditingController _minimum;
  String? _error;
  bool _submitting = false;
  List<CompatibilityModel> _models = [];
  String? _modelsError;

  bool get _editing => widget.item != null;

  Future<void> _loadModels() async {
    try {
      final models = await context
          .read<InventoryState>()
          .listCompatibilityModels();
      if (mounted) setState(() => _models = models);
    } catch (e, st) {
      debugPrint('ItemSheet._loadModels failed: $e\n$st');
      if (mounted) {
        setState(() => _modelsError = 'No se pudieron cargar los modelos.');
      }
    }
  }

  void _setModels(Iterable<String> ids) =>
      _update((_) => _with(compatibleModelIds: ids.toSet().toList()));

  List<Widget> _compatibility() {
    final selected = _draft.compatibleModelIds.toSet();
    final brands = <String, List<CompatibilityModel>>{};
    for (final m in _models) {
      brands.putIfAbsent(m.brandName, () => []).add(m);
    }
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Sirve para cualquier equipo'),
        value: _draft.isUniversal,
        onChanged: (v) => _update((_) => _with(isUniversal: v)),
      ),
      if (!_draft.isUniversal) ...[
        const Text(
          'Modelos compatibles. Los equipos cuyo kit base incluye el ítem ya cuentan; sin modelos ni kit no aparece en ninguno.',
          style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
        ),
        if (_modelsError != null)
          Text(
            _modelsError!,
            style: const TextStyle(color: AppColors.signalRed, fontSize: 12),
          ),
        for (final brand in brands.entries) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  brand.key,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () =>
                    _setModels([...selected, ...brand.value.map((m) => m.id)]),
                child: Text('Todos ${brand.key}'),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in brand.value)
                ClayChoiceChip(
                  label: Text(m.name),
                  selected: selected.contains(m.id),
                  onSelected: (_) => _setModels(
                    selected.contains(m.id)
                        ? selected.where((id) => id != m.id)
                        : [...selected, m.id],
                  ),
                ),
            ],
          ),
        ],
      ],
    ];
  }

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _draft = item == null
        ? const ItemDraft(unit: 'und')
        : ItemDraft.fromItem(item);
    _name = TextEditingController(text: _draft.name);
    _unit = TextEditingController(text: _draft.unit);
    _grams = TextEditingController(text: _draft.gramsPerBag?.toString() ?? '');
    _minimum = TextEditingController(text: '${_draft.minimumStock}');
    _loadModels();
  }

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    _grams.dispose();
    _minimum.dispose();
    super.dispose();
  }

  void _update(ItemDraft Function(ItemDraft) change) => setState(() {
    _draft = change(_draft);
    _error = null;
  });

  ItemDraft _with({
    String? name,
    String? category,
    String? unit,
    int? gramsPerBag,
    bool clearGrams = false,
    int? minimumStock,
    bool? isActive,
    bool? isUniversal,
    List<String>? compatibleModelIds,
  }) => ItemDraft(
    name: name ?? _draft.name,
    category: category ?? _draft.category,
    unit: unit ?? _draft.unit,
    gramsPerBag: clearGrams ? null : (gramsPerBag ?? _draft.gramsPerBag),
    minimumStock: minimumStock ?? _draft.minimumStock,
    isActive: isActive ?? _draft.isActive,
    isUniversal: isUniversal ?? _draft.isUniversal,
    compatibleModelIds: compatibleModelIds ?? _draft.compatibleModelIds,
  );

  Future<void> _submit(InventoryState state) async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await state.saveItem(widget.item?.id, _draft);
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

  void _setCategory(String key) => _update((_) {
    // Al elegir Revelador la unidad queda fija en gramos; al salir de ahí se limpia el tamaño de bolsa.
    final toRevealer = isRevealerCategory(key);
    if (toRevealer) {
      _unit.text = 'g';
    } else if (isRevealerCategory(_draft.category)) {
      _unit.clear();
      _grams.clear();
    }
    return _with(
      category: key,
      unit: toRevealer
          ? 'g'
          : (isRevealerCategory(_draft.category) ? '' : null),
      clearGrams: !toRevealer,
    );
  });

  @override
  Widget build(BuildContext context) {
    final state = context.read<InventoryState>();
    final revealer = isRevealerCategory(_draft.category);
    return SheetForm(
      icon: _editing ? Icons.edit_outlined : Icons.add_box_outlined,
      title: _editing ? 'Editar ítem' : 'Nuevo ítem',
      description: _editing
          ? 'Cambia sus datos, su alerta de stock o en qué equipos sirve.'
          : 'Créalo en el catálogo; luego registra una entrada para darle saldo.',
      error: _error,
      pending: _draft.validate(),
      submitting: _submitting,
      submitLabel: _editing ? 'Guardar cambios' : 'Crear ítem',
      onSubmit: () => _submit(state),
      children: [
        FormSection(
          icon: Icons.badge_outlined,
          title: 'Datos del ítem',
          fields: [
            TextField(
              controller: _name,
              maxLength: inventoryItemNameMax,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (v) => _update((_) => _with(name: v)),
              decoration: const InputDecoration(
                labelText: 'Nombre *',
                hintText: 'Ej: Fusor',
              ),
            ),
            const Text(
              'Categoría',
              style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                for (final e in inventoryCategories.entries)
                  ClayChoiceChip(
                    label: Text(e.value),
                    selected: _draft.category == e.key,
                    onSelected: (_) => _setCategory(e.key),
                  ),
              ],
            ),
            if (_editing)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Activo'),
                subtitle: const Text('Un ítem inactivo deja de ofrecerse.'),
                value: _draft.isActive,
                onChanged: (v) => _update((_) => _with(isActive: v)),
              ),
          ],
        ),
        FormSection(
          icon: Icons.notifications_active_outlined,
          title: 'Unidad y alerta',
          fields: [
            TextField(
              controller: _unit,
              enabled: !revealer,
              maxLength: inventoryUnitMax,
              onChanged: (v) => _update((_) => _with(unit: v)),
              decoration: const InputDecoration(
                labelText: 'Unidad de medida',
                hintText: 'und',
              ),
            ),
            TextField(
              controller: _minimum,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) =>
                  _update((_) => _with(minimumStock: int.tryParse(v) ?? 0)),
              decoration: InputDecoration(
                labelText: revealer ? 'Stock mínimo (g)' : 'Stock mínimo',
                helperText: '0 = sin alerta',
              ),
            ),
            if (revealer) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _grams,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (v) => _update((_) {
                  final n = int.tryParse(v);
                  return _with(gramsPerBag: n, clearGrams: n == null);
                }),
                decoration: const InputDecoration(
                  labelText: 'Gramos por bolsa *',
                  hintText: '500',
                  helperText: 'Las compras entran en bolsas y se convierten a gramos con este tamaño.',
                  helperMaxLines: 3,
                ),
              ),
            ],
          ],
        ),
        FormSection(
          icon: Icons.devices_other_outlined,
          title: 'Compatibilidad',
          fields: _compatibility(),
        ),
      ],
    );
  }
}
