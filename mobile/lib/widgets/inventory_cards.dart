import 'dart:async';

import 'package:flutter/material.dart';

import '../models/inventory_admin.dart';
import '../theme/app_theme.dart';
import '../utils/date_only.dart';
import '../utils/grams_display.dart';
import 'clay_icon_badge.dart';
import 'clay_surface.dart';
import 'detail_kit.dart';
import 'sheet_frame.dart';

// Piezas de las pantallas de inventario (admin, coordinador y técnico).

class InventoryPill extends StatelessWidget {
  const InventoryPill(this.text, this.color, {super.key});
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

/// "Buscar ítem": espera una pausa al escribir antes de avisar.
class ItemSearchField extends StatefulWidget {
  const ItemSearchField({
    super.key,
    required this.initialValue,
    required this.onSearch,
  });
  final String initialValue;
  final ValueChanged<String> onSearch;

  @override
  State<ItemSearchField> createState() => ItemSearchFieldState();
}

class ItemSearchFieldState extends State<ItemSearchField> {
  static const _debounce = Duration(milliseconds: 350);
  late final _controller = TextEditingController(text: widget.initialValue);
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String value) {
    setState(() {});
    _timer?.cancel();
    _timer = Timer(_debounce, () => widget.onSearch(value));
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    textInputAction: TextInputAction.search,
    onChanged: _changed,
    decoration: InputDecoration(
      labelText: 'Buscar ítem',
      prefixIcon: const Icon(Icons.search),
      suffixIcon: _controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Limpiar',
              icon: const Icon(Icons.clear),
              onPressed: () {
                _timer?.cancel();
                setState(_controller.clear);
                widget.onSearch('');
              },
            ),
    ),
  );
}

class StockCard extends StatelessWidget {
  const StockCard({super.key, required this.row});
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
                child: InventoryPill(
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

class MovementCard extends StatelessWidget {
  const MovementCard({super.key, required this.movement});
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
    final detail = movement.detail;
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
                if (who != null &&
                    who.isNotEmpty &&
                    !(movement.type == 'Consumo' && detail != null))
                  Text(
                    '${movement.type.startsWith('Traspaso') ? 'Envió' : 'Registró'}: $who',
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                  ),
                if (detail != null && detail.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: NoteBox(
                      icon: negative
                          ? Icons.output_outlined
                          : Icons.input_outlined,
                      color: color,
                      text: detail,
                    ),
                  ),
                if (notes != null && notes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Nota: $notes',
                      style: const TextStyle(fontSize: 12),
                    ),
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

class LoadMoreButton extends StatelessWidget {
  const LoadMoreButton({
    super.key,
    required this.loading,
    required this.onPressed,
  });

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
