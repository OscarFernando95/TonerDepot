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
import '../../widgets/clay_segmented_control.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/grouped_collapse.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/record_card.dart';
import '../../widgets/view_mode_toggle.dart';

/// Orden y nombres de las urgencias (los mismos de la web).
const _urgencies = {
  'overdue': ('Vencido', Icons.error_outline, AppColors.signalRed),
  'urgent': ('Muy próximo', Icons.priority_high, Color(0xFFE8730C)),
  'soon': ('Próximo', Icons.schedule, AppColors.signalAmber),
  'far': ('Lejano', Icons.event_available_outlined, AppColors.signalBlue),
};

/// Espejo de MaintenanceSchedulesView.vue ("Cronogramas"). La cabecera (urgencias con su cantidad, acciones y
/// filtros) se desplaza junto con la lista para que en un celular no le quite todo el alto. "Evaluar ahora" solo para
/// Administrador, como en la web. Los filtros son client-side sobre lo ya cargado. El toggle de agrupación ciudad →
/// cliente → contrato replica el de Activos.
class MaintenanceSchedulesListScreen extends StatelessWidget {
  const MaintenanceSchedulesListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.read<AuthState>().hasRole(RoleNames.administrador);
    return ChangeNotifierProvider(
      create: (_) => MaintenanceSchedulesState(ApiClient.instance)..load(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Consumer<MaintenanceSchedulesState>(
          builder: (context, state, _) {
            if (state.loading && state.schedules.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.error != null && state.schedules.isEmpty) {
              return Column(
                children: [
                  Expanded(child: PlaceholderScreen.error(state.error!)),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: TextButton.icon(
                      onPressed: state.load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reintentar'),
                    ),
                  ),
                ],
              );
            }
            return ViewModeBuilder(
              screen: 'maintenance-schedules',
              builder: (context, compact, toggle) => RefreshIndicator(
                onRefresh: state.load,
                child: _list(
                  context,
                  state,
                  _Header(
                    state: state,
                    isAdmin: isAdmin,
                    compact: compact,
                    onToggle: toggle,
                  ),
                  compact,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    MaintenanceSchedulesState state,
    Widget header,
    bool compact,
  ) {
    const padding = EdgeInsets.fromLTRB(16, 12, 16, 24);
    final schedules = state.filtered;
    if (schedules.isNotEmpty && state.viewMode == 'grouped') {
      return GroupedCollapseList<MaintenanceSchedule>(
        header: header,
        padding: padding,
        groups: state.groupedByCity,
        itemBuilder: (context, schedule) =>
            _ScheduleItem(schedule: schedule, compact: compact),
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      itemCount: schedules.isEmpty ? 2 : schedules.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return header;
        if (schedules.isEmpty) return _Empty(state: state);
        return _ScheduleItem(schedule: schedules[index - 1], compact: compact);
      },
    );
  }
}

/// Lista vacía: dice qué filtro la dejó así y ofrece quitarlo.
class _Empty extends StatelessWidget {
  const _Empty({required this.state});

  final MaintenanceSchedulesState state;

  @override
  Widget build(BuildContext context) {
    final urgency = _urgencies[state.urgencyFilter]?.$1;
    final otherFilters =
        state.cityFilter != null ||
        state.clientFilter != null ||
        state.contractFilter != null;
    final String text;
    if (urgency != null) {
      text =
          'No hay cronogramas en «$urgency»'
          '${otherFilters ? ' con los filtros de ciudad, cliente o contrato elegidos' : ''}.';
    } else if (otherFilters) {
      text = 'No hay cronogramas que coincidan con los filtros.';
    } else {
      text = 'No hay cronogramas registrados.';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          EmptyHint(icon: Icons.event_repeat_outlined, text: text),
          if (urgency != null || otherFilters)
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: state.clearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined),
              label: const Text('Ver todos'),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatefulWidget {
  const _Header({
    required this.state,
    required this.isAdmin,
    required this.compact,
    required this.onToggle,
  });

  final MaintenanceSchedulesState state;
  final bool isAdmin;
  final bool compact;
  final VoidCallback onToggle;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  bool? _showFilters;

  Future<void> _run(Future<String> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    final message = await action();
    messenger.showSnackBar(appSnackBar(message));
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final counts = state.urgencyCounts;
    final active = [
      state.cityFilter,
      state.clientFilter,
      state.contractFilter,
    ].nonNulls.length;
    // Sin haberlo tocado, el panel se abre solo si ya hay filtros puestos.
    final showFilters = _showFilters ?? active > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, entry) in _urgencies.entries.indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _UrgencyTile(
                    label: entry.value.$1,
                    icon: entry.value.$2,
                    color: entry.value.$3,
                    count: counts[entry.key] ?? 0,
                    selected: state.urgencyFilter == entry.key,
                    onTap: () => state.setUrgencyFilter(
                      state.urgencyFilter == entry.key ? null : entry.key,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        ActionBar(
          actions: [
            HeroAction(
              icon: Icons.autorenew,
              label: 'Regenerar faltantes',
              onTap: state.busyWithAction ? null : () => _run(state.backfill),
            ),
            if (widget.isAdmin)
              HeroAction(
                icon: Icons.play_circle_outline,
                label: 'Evaluar ahora',
                onTap: state.busyWithAction
                    ? null
                    : () => _run(state.evaluateNow),
              ),
          ],
        ),
        if (state.busyWithAction)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(),
          ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => setState(() => _showFilters = !showFilters),
              icon: Icon(showFilters ? Icons.expand_less : Icons.tune),
              label: Text(active == 0 ? 'Filtros' : 'Filtros ($active)'),
            ),
            ViewModeButton(compact: widget.compact, onPressed: widget.onToggle),
          ],
        ),
        if (showFilters)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                ListFilterDropdown(
                  key: ValueKey('city-${state.cityFilter}'),
                  label: 'Ciudad',
                  value: state.cityFilter,
                  options: [for (final c in state.cityOptions) (c, c)],
                  onChanged: state.setCityFilter,
                ),
                ListFilterDropdown(
                  key: ValueKey('client-${state.clientFilter}'),
                  label: 'Cliente',
                  value: state.clientFilter,
                  options: state.clientOptions,
                  onChanged: state.setClientFilter,
                ),
                ListFilterDropdown(
                  key: ValueKey('contract-${state.contractFilter}'),
                  label: 'Contrato',
                  value: state.contractFilter,
                  options: state.contractOptions,
                  onChanged: state.setContractFilter,
                ),
              ],
            ),
          ),
        ClaySegmentedControl<String>(
          selected: state.viewMode,
          onChanged: state.setViewMode,
          segments: const [
            ClaySegment(value: 'grouped', label: 'Por ciudad'),
            ClaySegment(value: 'flat', label: 'Sin agrupar'),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

/// Contador de una urgencia que además filtra la lista al tocarlo.
class _UrgencyTile extends StatelessWidget {
  const _UrgencyTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: color.withValues(alpha: selected ? 0.24 : 0.09),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? color : Colors.transparent,
            width: 2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Column(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ).merge(AppTextStyles.tabularNumber),
                  ),
                ),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 11,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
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
