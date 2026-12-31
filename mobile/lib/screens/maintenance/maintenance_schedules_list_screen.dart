import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance_order.dart';
import '../../models/maintenance_schedule.dart';
import '../../models/role_names.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';
import '../../state/maintenance_schedules_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/clay_segmented_control.dart';
import '../../widgets/grouped_collapse.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/record_card.dart';
import '../../widgets/view_mode_toggle.dart';

/// Espejo de MaintenanceSchedulesView.vue. Las acciones globales
/// (regenerar faltantes / evaluar ahora) van en una barra de botones bajo el
/// AppBar del shell; "Evaluar ahora" solo para Administrador, como en la web.
/// Los filtros de ciudad/cliente/contrato son también client-side sobre lo
/// ya cargado, igual que urgencia. El toggle de agrupación ciudad → cliente
/// → contrato replica exactamente el de Activos (mismo patrón de la web).
class MaintenanceSchedulesListScreen extends StatelessWidget {
  const MaintenanceSchedulesListScreen({super.key});

  static const _urgencies = {
    'overdue': 'Vencido',
    'urgent': 'Muy próximo',
    'soon': 'Próximo',
    'far': 'Lejano',
  };

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MaintenanceSchedulesState(ApiClient.instance)..load(),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Consumer<MaintenanceSchedulesState>(
            builder: (context, state, _) {
              final isAdmin = context.read<AuthState>().hasRole(
                RoleNames.administrador,
              );
              return ViewModeBuilder(
                screen: 'maintenance-schedules',
                builder: (context, compact, toggle) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: state.busyWithAction
                                  ? null
                                  : () => _run(context, state.backfill),
                              child: const Text('Regenerar faltantes'),
                            ),
                          ),
                          if (isAdmin) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: state.busyWithAction
                                    ? null
                                    : () => _run(context, state.evaluateNow),
                                child: const Text('Evaluar ahora'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ClayChoiceChip(
                            label: const Text('Todos'),
                            selected: state.urgencyFilter == null,
                            onSelected: (_) => state.setUrgencyFilter(null),
                          ),
                          for (final entry in _urgencies.entries)
                            ClayChoiceChip(
                              label: Text(entry.value),
                              selected: state.urgencyFilter == entry.key,
                              onSelected: (_) =>
                                  state.setUrgencyFilter(entry.key),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ListFilterDropdown(
                            label: 'Ciudad',
                            value: state.cityFilter,
                            options: [
                              for (final c in state.cityOptions) (c, c),
                            ],
                            onChanged: state.setCityFilter,
                          ),
                          ListFilterDropdown(
                            label: 'Cliente',
                            value: state.clientFilter,
                            options: state.clientOptions,
                            onChanged: state.setClientFilter,
                          ),
                          ListFilterDropdown(
                            label: 'Contrato',
                            value: state.contractFilter,
                            options: state.contractOptions,
                            onChanged: state.setContractFilter,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      child: ClaySegmentedControl<String>(
                        selected: state.viewMode,
                        onChanged: state.setViewMode,
                        segments: const [
                          ClaySegment(
                            value: 'grouped',
                            label: 'Agrupar por ciudad',
                          ),
                          ClaySegment(value: 'flat', label: 'Sin agrupar'),
                        ],
                      ),
                    ),
                    ViewModeBar(compact: compact, onPressed: toggle),
                    Expanded(
                      child: _Body(state: state, compact: compact),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  static Future<void> _run(
    BuildContext context,
    Future<String> Function() action,
  ) async {
    final message = await action();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(appSnackBar(message));
    }
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.state, required this.compact});

  final MaintenanceSchedulesState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (state.loading && state.schedules.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.schedules.isEmpty) {
      return PlaceholderScreen.error(state.error!);
    }
    final schedules = state.filtered;
    if (schedules.isEmpty) {
      return const PlaceholderScreen(
        title: 'Sin cronogramas',
        message: 'No hay cronogramas que coincidan con el filtro.',
      );
    }
    if (state.viewMode == 'grouped') {
      return RefreshIndicator(
        onRefresh: state.load,
        child: GroupedCollapseList<MaintenanceSchedule>(
          groups: state.groupedByCity,
          itemBuilder: (context, schedule) =>
              _ScheduleItem(schedule: schedule, compact: compact),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: state.load,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels >=
              notification.metrics.maxScrollExtent - 200) {
            state.loadMore();
          }
          return false;
        },
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          itemCount: schedules.length + (state.hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= schedules.length) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _ScheduleItem(schedule: schedules[index], compact: compact);
          },
        ),
      ),
    );
  }
}

class _ScheduleItem extends StatelessWidget {
  const _ScheduleItem({required this.schedule, required this.compact});

  final MaintenanceSchedule schedule;
  final bool compact;

  /// Mismos colores/cortes que StatusChip.urgency (far/soon/urgent/overdue).
  Color get _urgencyColor {
    switch (schedule.urgency) {
      case 'soon':
        return AppColors.signalAmber;
      case 'urgent':
        return const Color(0xFFE8730C);
      case 'overdue':
        return AppColors.signalRed;
      default:
        return AppColors.signalBlue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prints = schedule.printsRemaining;
    final days = schedule.daysRemaining;
    void open() => context.push('/maintenance-schedules/${schedule.id}');
    if (compact) {
      return CompactRow(
        accent: _urgencyColor,
        title: '${schedule.assetBrandName} ${schedule.assetModel}',
        subtitle: [
          schedule.clientName,
          if (prints != null) '$prints impr.',
          if (days != null) '$days días',
          if (!schedule.isActive) 'Pausado',
        ].join(' · '),
        trailing: StatusChip.urgency(schedule.urgency),
        onTap: open,
      );
    }
    return RecordCard(
      onTap: open,
      icon: Icons.event_repeat_outlined,
      accent: _urgencyColor,
      title: '${schedule.assetBrandName} ${schedule.assetModel}',
      subtitle: 'Serie ${schedule.assetSerialNumber}',
      status: StatusChip.urgency(schedule.urgency),
      lines: [
        (
          Icons.business_outlined,
          [
            schedule.clientName,
            schedule.cityName,
            schedule.area,
          ].whereType<String>().join(' — '),
        ),
        if (prints != null || days != null || !schedule.isActive)
          (
            Icons.schedule_outlined,
            [
              if (prints != null) 'Faltan $prints impr.',
              if (days != null) '$days días',
              if (!schedule.isActive) 'Pausado',
            ].join(' · '),
          ),
        if (schedule.lastMaintenanceAt != null)
          (
            Icons.history,
            'Último ${MaintenanceOrder.formatScheduledDate(schedule.lastMaintenanceAt!)}'
                '${schedule.lastMaintenanceCodes.isEmpty ? '' : ' (${schedule.lastMaintenanceCodes.join(', ')})'}',
          ),
      ],
      metricLabel: 'Último contador',
      metricValue: counterLabel(schedule.lastKnownCounter),
    );
  }
}
