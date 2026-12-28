import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance_schedule.dart';
import '../../services/api_client.dart';
import '../../state/maintenance_schedule_detail_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/status_chip.dart';
import '../../utils/date_only.dart';
import '../../widgets/app_feedback.dart';

String _date(String? iso) =>
    iso == null ? '—' : formatDateOnly(DateTime.parse(iso).toLocal());

// Espejo del color de urgencia de _urgencyColor en
// maintenance_schedules_list_screen.dart.
Color _urgencyColor(String urgency) {
  switch (urgency) {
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

class MaintenanceScheduleDetailScreen extends StatelessWidget {
  const MaintenanceScheduleDetailScreen({super.key, required this.scheduleId});

  final String scheduleId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) =>
          MaintenanceScheduleDetailState(ApiClient.instance, scheduleId)
            ..load(),
      child: Scaffold(
        appBar: AppBar(
          title: const ScreenTitle(
            icon: Icons.event_repeat_outlined,
            title: 'Cronograma',
            subtitle: 'Plan del equipo',
          ),
        ),
        body: const _Body(),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body();

  Future<void> _toggle(
    BuildContext context,
    MaintenanceScheduleDetailState state,
    MaintenanceSchedule schedule,
  ) async {
    final next = !schedule.isActive;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(next ? '¿Activar cronograma?' : '¿Pausar cronograma?'),
        content: Text('${schedule.assetBrandName} ${schedule.assetModel}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(next ? 'Activar' : 'Pausar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final error = await state.setStatus(next);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(appResultSnackBar(error, 'Cronograma actualizado.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<MaintenanceScheduleDetailState>();
    final schedule = state.schedule;
    if (state.loading && schedule == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (schedule == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            state.error ?? 'No se pudo cargar el cronograma.',
            style: const TextStyle(color: AppColors.signalRed),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final prints = schedule.printsRemaining;
    final days = schedule.daysRemaining;

    return RefreshIndicator(
      onRefresh: state.load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          HeroCard(
            icon: Icons.event_repeat_outlined,
            title: '${schedule.assetBrandName} ${schedule.assetModel}',
            subtitle: 'Serie ${schedule.assetSerialNumber}',
            accent: _urgencyColor(schedule.urgency),
            chips: [
              StatusChip.urgency(schedule.urgency),
              StatusChip.activeState(schedule.isActive),
            ],
            body: [
              StatRow(
                tiles: [
                  StatTile(
                    icon: Icons.print_outlined,
                    value: '${prints ?? '—'}',
                    label: 'Impresiones que faltan',
                    color: _urgencyColor(schedule.urgency),
                  ),
                  StatTile(
                    icon: Icons.calendar_today_outlined,
                    value: '${days ?? '—'}',
                    label: 'Días que faltan',
                    color: _urgencyColor(schedule.urgency),
                  ),
                  StatTile(
                    icon: Icons.speed_outlined,
                    value: '${schedule.lastKnownCounter ?? '—'}',
                    label: 'Último contador',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FactRow(
                icon: Icons.business_outlined,
                label: schedule.clientName,
                value: [
                  ?schedule.clientLocationName,
                  ?schedule.cityName,
                  ?schedule.area,
                ].join(' — '),
              ),
              FactRow(
                icon: Icons.task_alt,
                label: 'Último mantenimiento',
                value:
                    '${_date(schedule.lastMaintenanceAt)}'
                    '${schedule.lastMaintenanceCodes.isEmpty ? '' : ' (${schedule.lastMaintenanceCodes.join(', ')})'}',
              ),
              FactRow(
                icon: Icons.upcoming_outlined,
                label: 'Próximo',
                value:
                    '${schedule.nextMaintenanceAt == null ? 'por contador' : _date(schedule.nextMaintenanceAt)} / ${schedule.nextMaintenanceCounter}'
                    '${schedule.nextMaintenanceCodes.isEmpty ? '' : ' (${schedule.nextMaintenanceCodes.join(', ')})'}',
              ),
            ],
            actions: [
              HeroAction(
                icon: schedule.isActive
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
                label: schedule.isActive
                    ? 'Pausar cronograma'
                    : 'Activar cronograma',
                primary: !schedule.isActive,
                onTap: state.busyWithAction
                    ? null
                    : () => _toggle(context, state, schedule),
              ),
            ],
          ),
          SectionHeader(
            icon: Icons.assignment_outlined,
            title: 'Órdenes generadas',
            count: state.orders.length,
          ),
          if (state.orders.isEmpty)
            const EmptyHint(
              icon: Icons.assignment_outlined,
              text: 'Este cronograma todavía no generó órdenes.',
            )
          else
            for (final order in state.orders)
              ClayCard(
                onTap: () => context.push('/maintenance-orders/${order.id}'),
                child: Row(
                  children: [
                    const Icon(Icons.event_outlined, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _date(order.scheduledDate),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    StatusChip(value: order.status),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
