import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance_order.dart';
import '../../models/maintenance_thread_text.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../state/my_maintenance_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/machine_bits.dart';
import '../../widgets/work_card_frame.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/list_search_field.dart';
import '../../widgets/maintenance_order_thread.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/view_mode_toggle.dart';

/// Portal Cliente — mantenimientos programados de sus equipos, solo lectura. `MyMaintenanceState` se instancia local
/// a esta pantalla (igual que MyAssetsState): solo la usa esta ruta.
class MyMaintenanceScreen extends StatelessWidget {
  const MyMaintenanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MyMaintenanceState(ApiClient.instance)..load(),
      child: const _MyMaintenanceBody(),
    );
  }
}

class _MyMaintenanceBody extends StatelessWidget {
  const _MyMaintenanceBody();

  @override
  Widget build(BuildContext context) {
    return Consumer<MyMaintenanceState>(
      builder: (context, state, _) {
        if (state.loading && state.orders.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.orders.isEmpty) {
          return PlaceholderScreen.error(state.error!);
        }
        if (state.orders.isEmpty) {
          // ListView para que el pull-to-refresh también funcione sin datos.
          return RefreshIndicator(
            onRefresh: state.load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(
                  height: 420,
                  child: PlaceholderScreen(
                    title: 'Sin mantenimientos',
                    message: 'Cuando se programe un mantenimiento para tus equipos lo verás aquí.',
                  ),
                ),
              ],
            ),
          );
        }
        final upcoming = state.upcoming;
        final finished = state.finished;
        final shownCount = upcoming.length + finished.length;
        return ViewModeBuilder(
          screen: 'my-maintenance',
          builder: (context, compact, toggle) => RefreshIndicator(
            onRefresh: state.load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _MaintenanceFilters(state: state, shownCount: shownCount),
                ViewModeBar(compact: compact, onPressed: toggle),
                if (shownCount == 0)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'Ningún mantenimiento coincide con los filtros.',
                      ),
                    ),
                  ),
                if (upcoming.isNotEmpty) ...[
                  const _SectionTitle('Programados'),
                  for (final order in upcoming) _entry(order, compact),
                  const SizedBox(height: 8),
                ],
                if (finished.isNotEmpty) ...[
                  const _SectionTitle('Finalizados'),
                  for (final order in finished) _entry(order, compact),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _entry(MaintenanceOrder order, bool compact) {
    final card = _MaintenanceCard(order: order);
    if (!compact) return card;
    return ExpandableCompactRow(
      key: ValueKey(order.id),
      accent: StatusLabels.colorFor(order.status),
      title: '${order.assetBrandName} ${order.assetModel}',
      subtitle:
          'Objetivo ${MaintenanceOrder.formatScheduledDate(order.scheduledDate)}'
          ' · Serie ${order.assetSerialNumber}',
      trailing: StatusChip.clientOrder(order.status),
      card: card,
    );
  }
}

/// Buscador y filtro de estado (espejo de los de MyMaintenanceView.vue).
class _MaintenanceFilters extends StatelessWidget {
  const _MaintenanceFilters({required this.state, required this.shownCount});

  final MyMaintenanceState state;
  final int shownCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListSearchField(
            hint: 'Buscar por serie, modelo o marca',
            initialValue: state.search,
            onChanged: state.setSearch,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ListFilterDropdown(
                label: 'Estado',
                value: state.statusFilter,
                options: [
                  for (final e in StatusLabels.clientOrder.entries)
                    (e.key, e.value),
                ],
                allLabel: 'Todos',
                onChanged: state.setStatusFilter,
              ),
              if (state.hasFilters)
                TextButton(
                  onPressed: state.clearFilters,
                  child: const Text('Limpiar filtros'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$shownCount ${shownCount == 1 ? 'resultado' : 'resultados'}',
            style: const TextStyle(color: AppColors.inkSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 13,
          color: AppColors.inkSecondary,
        ),
      ),
    );
  }
}

class _MaintenanceCard extends StatelessWidget {
  const _MaintenanceCard({required this.order});

  final MaintenanceOrder order;

  @override
  Widget build(BuildContext context) {
    final place = [
      order.clientLocationName,
      order.cityName,
    ].whereType<String>().join(' · ');
    final includes = order.includesLabels;
    final done = order.status == 'Completada';
    final plannedLabel = clientPlannedLabel(order);
    final planned = order.plannedAt != null;
    return WorkCardFrame(
      accent: StatusLabels.colorFor(order.status),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: Icons.build_outlined,
                color: StatusLabels.colorFor(order.status),
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${order.assetBrandName} ${order.assetModel}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'Serie ${order.assetSerialNumber}',
                      style: const TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              StatusChip.clientOrder(order.status),
            ],
          ),
          if (place.isNotEmpty)
            MachineInfoLine(icon: Icons.business_outlined, text: place),
          if (order.technicianName != null)
            MachineInfoLine(
              icon: Icons.person_outline,
              text: 'Técnico: ${order.technicianName}',
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              WorkChip(
                icon: Icons.flag_outlined,
                label:
                    'Objetivo ${MaintenanceOrder.formatScheduledDate(order.scheduledDate)}',
              ),
              if (plannedLabel != null)
                WorkChip(
                  icon: planned
                      ? Icons.event_available_outlined
                      : Icons.event_busy_outlined,
                  label: plannedLabel,
                  color: planned
                      ? AppColors.signalBlue
                      : AppColors.inkSecondary,
                ),
              if (done && order.completedAt != null)
                WorkChip(
                  icon: Icons.check_circle_outline,
                  label:
                      'Realizada ${MaintenanceOrder.formatScheduledDate(order.completedAt!)}',
                  color: AppColors.signalBlue,
                ),
            ],
          ),
          if (includes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Incluye: ${includes.join(', ')}',
              style: const TextStyle(
                color: AppColors.inkSecondary,
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => MaintenanceOrderThreadSheet.show(
                context,
                orderId: order.id,
                title: '${order.assetBrandName} ${order.assetModel}',
                readOnly: order.isThreadReadOnly,
                helpText: order.isOpen
                    ? 'Si la fecha no te sirve, cuéntanos y reprogramamos.'
                    : null,
              ),
              icon: const Icon(Icons.chat_bubble_outline, size: 18),
              label: Text(commentsButtonLabel(order.commentCount)),
            ),
          ),
        ],
      ),
    );
  }
}
