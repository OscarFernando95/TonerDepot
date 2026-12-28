import 'package:flutter/material.dart';

import '../../widgets/detail_kit.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/dashboard_summary.dart';
import '../../services/api_client.dart';
import '../../state/dashboard_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_segmented_control.dart';
import '../../widgets/clay_surface.dart';

/// Espejo de DashboardView.vue para Administrador/Coordinador — recortado a
/// tarjetas + listas (nada de `el-table`/`el-progress`, no tienen sentido en
/// una pantalla angosta). DashboardState se instancia local a esta pantalla.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => DashboardState(ApiClient.instance)..load(),
      child: const _DashboardBody(),
    );
  }
}

class _DashboardBody extends StatelessWidget {
  const _DashboardBody();

  static const _periods = [7, 30, 90];

  String _formatHours(double? value) =>
      value == null ? 'Sin datos' : '${value.toStringAsFixed(1)} h';
  String _formatPercentage(double? value) =>
      value == null ? 'Sin datos' : '${value.toStringAsFixed(0)}%';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<DashboardState>();
    final summary = state.summary;

    return RefreshIndicator(
      onRefresh: state.load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          HeroCard(
            icon: Icons.insights_outlined,
            title: 'Indicadores',
            subtitle: 'Operación de los últimos ${state.periodDays} días',
          ),
          const SizedBox(height: 12),
          ClaySegmentedControl<int>(
            selected: state.periodDays,
            onChanged: state.setPeriod,
            segments: [
              for (final days in _periods)
                ClaySegment(value: days, label: '$days días'),
            ],
          ),
          const SizedBox(height: 16),
          if (state.loading && summary == null)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            ),
          if (state.error != null && summary == null)
            NoteBox(
              icon: Icons.error_outline,
              color: AppColors.signalRed,
              text: state.error!,
            ),
          if (summary != null) ..._buildContent(context, summary),
        ],
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context, DashboardSummary summary) {
    final backlogTotal = summary.ticketsByCity.fold<int>(
      0,
      (sum, c) => sum + c.openCount + c.unassignedCount,
    );

    return [
      if (summary.expiredContracts.isNotEmpty) ...[
        _ExpiredContractsCard(contracts: summary.expiredContracts),
        const SizedBox(height: 16),
      ],
      // Dos Row en vez de GridView.count: cada tarjeta alta según su propio
      // contenido (el valor puede ser "Sin datos" o un número corto), un
      // aspect ratio fijo se desbordaba verticalmente con la insignia de
      // ícono nueva en cualquier tarjeta cuyo texto fuera más alto.
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _KpiCard(
              icon: Icons.timer_outlined,
              color: AppColors.signalBlue,
              label: 'MTTR',
              value: _formatHours(summary.mttr.averageResolutionHours),
              sub: '${summary.mttr.resolvedTicketCount} resueltos',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _KpiCard(
              icon: Icons.verified_outlined,
              color: AppColors.signalBlue,
              label: 'Cumplimiento SLA',
              value: _formatPercentage(
                summary.slaCompliance.overallCompliancePercentage,
              ),
              sub: 'Del período',
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _KpiCard(
              icon: Icons.build_outlined,
              color: AppColors.signalAmber,
              label: 'Mantenimientos a tiempo',
              value: _formatPercentage(
                summary.maintenanceCompliance.onTimePercentage,
              ),
              sub:
                  '${summary.maintenanceCompliance.onTimeCount} / ${summary.maintenanceCompliance.completedCount}',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _KpiCard(
              icon: Icons.confirmation_number_outlined,
              color: AppColors.signalRed,
              label: 'Backlog',
              value: '$backlogTotal',
              sub: '${summary.ticketsByCity.length} ciudad(es)',
            ),
          ),
        ],
      ),
      const SectionHeader(
        icon: Icons.location_city_outlined,
        title: 'Tickets por ciudad',
      ),
      if (summary.ticketsByCity.isEmpty)
        const EmptyHint(icon: Icons.task_alt, text: 'Sin tickets pendientes.')
      else
        ClaySurface(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final city in summary.ticketsByCity)
                _DataRow(
                  title: city.cityName,
                  color: city.unassignedCount > 0
                      ? AppColors.signalRed
                      : city.openCount > 0
                      ? AppColors.signalAmber
                      : AppColors.signalBlue,
                  trailing:
                      '${city.openCount} abiertos · ${city.unassignedCount} sin asignar',
                ),
            ],
          ),
        ),
      SectionHeader(
        icon: Icons.engineering_outlined,
        title: 'Utilización de técnicos',
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Sobre una base de ${summary.periodDays} días x 8 h por día.',
          style: const TextStyle(color: AppColors.inkSecondary, fontSize: 12),
        ),
      ),
      if (summary.technicianUtilization.isEmpty)
        const EmptyHint(
          icon: Icons.hourglass_empty,
          text: 'Sin registros de tiempo.',
        )
      else
        ClaySurface(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final tech in summary.technicianUtilization)
                _DataRow(
                  title: tech.technicianName,
                  color: tech.utilizationPercentage >= 90
                      ? AppColors.signalRed
                      : tech.utilizationPercentage >= 70
                      ? AppColors.signalAmber
                      : AppColors.signalBlue,
                  progress: (tech.utilizationPercentage / 100)
                      .clamp(0.0, 1.0)
                      .toDouble(),
                  trailing:
                      '${tech.hoursLogged.toStringAsFixed(1)} h · ${tech.utilizationPercentage.toStringAsFixed(0)}%',
                ),
            ],
          ),
        ),
      const SectionHeader(
        icon: Icons.verified_outlined,
        title: 'SLA por prioridad',
      ),
      ClaySurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final p in summary.slaCompliance.byPriority)
              _SlaPriorityRow(item: p),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.sub,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return ClaySurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClayIconBadge(icon: icon, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ).merge(AppTextStyles.tabularNumber),
            ),
          ),
          Text(
            sub,
            style: const TextStyle(color: AppColors.inkSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _DataRow extends StatelessWidget {
  const _DataRow({
    required this.title,
    required this.color,
    required this.trailing,
    this.progress,
  });

  final String title;
  final Color color;
  final String trailing;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                trailing,
                style: const TextStyle(
                  color: AppColors.inkSecondary,
                  fontSize: 12,
                ).merge(AppTextStyles.tabularNumber),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                color: color,
                backgroundColor: AppColors.neutralSoft,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SlaPriorityRow extends StatelessWidget {
  const _SlaPriorityRow({required this.item});

  final SlaPriorityCompliance item;

  Color get _color {
    final pct = item.compliancePercentage;
    if (pct == null) return AppColors.neutral;
    if (pct >= 90) return AppColors.signalBlue;
    if (pct >= 70) return AppColors.signalAmber;
    return AppColors.signalRed;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.priority,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                'Meta ${item.targetHours}h',
                style: const TextStyle(
                  color: AppColors.inkSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                item.compliancePercentage == null
                    ? 'Sin datos'
                    : '${item.compliancePercentage!.toStringAsFixed(0)}%',
                style: TextStyle(color: _color, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: item.compliancePercentage == null
                  ? 0
                  : (item.compliancePercentage! / 100).clamp(0, 1),
              minHeight: 8,
              backgroundColor: AppColors.neutralSoft,
              color: _color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${item.withinSlaCount} / ${item.resolvedCount} dentro de SLA',
            style: const TextStyle(color: AppColors.inkSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Alerta para el staff: contratos que ya terminaron y todavía tienen equipos vinculados.
class _ExpiredContractsCard extends StatelessWidget {
  const _ExpiredContractsCard({required this.contracts});
  final List<ExpiredContract> contracts;

  String _date(DateTime? d) {
    if (d == null) return 'sin fecha';
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    return ClaySurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(
              children: [
                ClayIconBadge(
                  icon: Icons.warning_amber_rounded,
                  color: AppColors.signalAmber,
                  size: 30,
                  iconSize: 16,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Contratos terminados con equipos vinculados',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Decide qué hacer con cada equipo: finaliza el vínculo o renueva el contrato.',
              style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
            ),
          ),
          for (final c in contracts)
            InkWell(
              onTap: () => context.push('/contracts/${c.contractId}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.clientName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${c.status} · terminó ${_date(c.endDate)}',
                            style: const TextStyle(
                              color: AppColors.inkSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${c.assetCount} equipo${c.assetCount == 1 ? '' : 's'}',
                      style: const TextStyle(
                        color: AppColors.signalAmber,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.neutral),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
