import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance_order.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../state/maintenance_orders_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/record_card.dart';
import '../../widgets/view_mode_toggle.dart';
import '../../widgets/work_card_frame.dart';

/// Espejo de MaintenanceOrdersView.vue — el backend ya devuelve todas las
/// órdenes para Staff, el filtro de estado es 100% client-side (igual que
/// en la web, que solo tiene una tabla `sortable`).
class MaintenanceOrdersListScreen extends StatelessWidget {
  const MaintenanceOrdersListScreen({super.key});

  static const _statuses = [
    'Pendiente',
    'Asignada',
    'EnProceso',
    'Completada',
    'Cancelada',
  ];

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MaintenanceOrdersState(ApiClient.instance)..load(),
      child: Consumer<MaintenanceOrdersState>(
        builder: (context, state, _) {
          return ViewModeBuilder(
            screen: 'maintenance-orders',
            builder: (context, compact, toggle) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ClayChoiceChip(
                        label: const Text('Todas'),
                        selected: state.statusFilter == null,
                        onSelected: (_) => state.setFilter(null),
                      ),
                      for (final status in _statuses)
                        ClayChoiceChip(
                          label: Text(status),
                          selected: state.statusFilter == status,
                          onSelected: (_) => state.setFilter(status),
                        ),
                    ],
                  ),
                ),
                ViewModeBar(compact: compact, onPressed: toggle),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      if (state.loading && state.orders.isEmpty) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (state.error != null && state.orders.isEmpty) {
                        return PlaceholderScreen.error(state.error!);
                      }
                      final orders = state.filtered;
                      if (orders.isEmpty) {
                        return const PlaceholderScreen(
                          title: 'Sin órdenes',
                          message:
                              'No hay órdenes que coincidan con el filtro.',
                        );
                      }
                      return RefreshIndicator(
                        onRefresh: state.load,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          itemCount: orders.length,
                          itemBuilder: (context, index) => _OrderListItem(
                            order: orders[index],
                            compact: compact,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OrderListItem extends StatelessWidget {
  const _OrderListItem({required this.order, required this.compact});

  final MaintenanceOrder order;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    void open() => context.push('/maintenance-orders/${order.id}');
    if (compact) {
      return CompactRow(
        accent: StatusLabels.colorFor(order.status),
        title: '${order.assetBrandName} ${order.assetModel}',
        subtitle: [
          order.scheduledDate.split('T').first,
          order.clientLocationName,
          order.technicianName ?? 'Sin técnico',
        ].whereType<String>().join(' · '),
        trailing: StatusChip(value: order.status),
        onTap: open,
      );
    }
    final person = order.attendingTechnicianName ?? order.technicianName;
    return RecordCard(
      onTap: open,
      icon: Icons.build_outlined,
      accent: StatusLabels.colorFor(order.status),
      title: '${order.assetBrandName} ${order.assetModel}',
      subtitle: [
        'Serie ${order.assetSerialNumber}',
        order.includesLabels.join(' + '),
        if (order.isManual) 'Manual',
      ].where((e) => e.isNotEmpty).join(' · '),
      status: order.attendingTechnicianName == null
          ? StatusChip(value: order.status)
          : WorkChip(
              icon: Icons.engineering_outlined,
              label:
                  'Mantenimiento en curso | ${order.attendingTechnicianName}',
              color: AppColors.signalBlue,
            ),
      lines: [
        if (order.clientName != null || order.clientLocationName != null)
          (
            Icons.business_outlined,
            [
              order.clientName,
              order.clientLocationName,
              order.cityName,
            ].whereType<String>().join(' — '),
          ),
        (
          Icons.person_outline,
          person == null ? 'Sin técnico asignado' : 'Técnico: $person',
        ),
        (
          Icons.event_outlined,
          'Programada ${MaintenanceOrder.formatScheduledDate(order.scheduledDate)}',
        ),
      ],
      description: order.descriptionLines,
      metricLabel: 'Último contador',
      metricValue: counterLabel(order.lastMeterReading),
    );
  }
}
