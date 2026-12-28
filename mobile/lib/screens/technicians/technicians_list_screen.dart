import 'package:flutter/material.dart';

import '../../widgets/detail_kit.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../models/technician.dart';
import '../../services/api_client.dart';
import '../../state/part_requests_state.dart';
import '../../state/technicians_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/part_request_card.dart';
import '../../utils/date_only.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/record_card.dart';
import '../common/placeholder_screen.dart';

/// Espejo de TechniciansView.vue — gestión de zonas (cobertura geográfica), no CRUD
/// de la persona/usuario técnico (eso vive en Usuarios, Fase F).
class TechniciansListScreen extends StatelessWidget {
  const TechniciansListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => TechniciansState(ApiClient.instance)..load(),
      child: Consumer2<TechniciansState, PartRequestsState>(
        builder: (context, state, requests, _) {
          final hasRequests =
              requests.requests.isNotEmpty || requests.error != null;
          if (!hasRequests) {
            if (state.loading && state.technicians.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.error != null && state.technicians.isEmpty) {
              return PlaceholderScreen.error(state.error!);
            }
            if (state.technicians.isEmpty) {
              return const PlaceholderScreen(
                title: 'Sin técnicos',
                message: 'No hay técnicos registrados.',
              );
            }
          }
          final grouped = groupPartRequests(
            requests.requests,
            state.technicians.map((t) => t.id),
          );
          Widget card(PartRequest r) => PartRequestCard(
            key: ValueKey(r.id),
            request: r,
            onAttend: () => requests.attend(r.id),
          );
          final children = <Widget>[
            if (requests.error != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      requests.error!,
                      style: const TextStyle(color: AppColors.signalRed),
                    ),
                  ),
                  TextButton(
                    onPressed: requests.load,
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            if (state.error != null && state.technicians.isEmpty)
              Text(
                state.error!,
                style: const TextStyle(color: AppColors.signalRed),
              ),
            ...grouped.others.map(card),
            for (final technician in state.technicians) ...[
              ...?grouped.byTechnician[technician.id]?.map(card),
              _TechnicianItem(technician: technician),
            ],
          ];
          return RefreshIndicator(
            onRefresh: () => Future.wait([state.load(), requests.load()]),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: children.length,
              itemBuilder: (context, index) => children[index],
            ),
          );
        },
      ),
    );
  }
}

class _TechnicianItem extends StatelessWidget {
  const _TechnicianItem({required this.technician});

  final Technician technician;

  // Mismos colores conceptuales que StatusLabels.technicianStatusColor /
  // StatusChip.technicianStatus — el badge es acento visual adicional, no
  // reemplaza el chip de estado.
  Color get _statusColor {
    switch (technician.status) {
      case 'Disponible':
        return AppColors.signalBlue;
      case 'Ocupado':
        return AppColors.signalAmber;
      case 'EnTransito':
        return AppColors.signalBlueBright;
      default:
        return AppColors.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    return RecordCard(
      showChevron: true,
      onTap: () async {
        await context.push(
          '/technicians/${technician.id}',
          extra: technician.fullName,
        );
        if (context.mounted) context.read<TechniciansState>().load();
      },
      icon: Icons.engineering_outlined,
      accent: _statusColor,
      title: technician.fullName,
      subtitle: technician.timeOffUntil == null
          ? null
          : 'Fuera hasta ${formatDateTimeShort(technician.timeOffUntil!)}',
      status: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          StatusChip.technicianStatus(technician.status),
          StatusChip.availability(
            technician.timeOffUntil != null
                ? 'timeOff'
                : (technician.isWorkingNow ? 'working' : 'offHours'),
          ),
        ],
      ),
      lines: [
        if (technician.phone != null) (Icons.phone_outlined, technician.phone!),
        (
          Icons.map_outlined,
          technician.zoneNames.isEmpty
              ? 'Sin zona'
              : technician.zoneNames.join(', '),
        ),
        (
          Icons.location_city_outlined,
          technician.coverageCityNames.isEmpty
              ? 'Sin municipios de cobertura'
              : technician.coverageCityNames.join(', '),
        ),
      ],
      footer: ActionBar(
        actions: [
          HeroAction(
            icon: Icons.map_outlined,
            label: 'Zonas y activos',
            primary: true,
            onTap: () async {
              await context.push(
                '/technicians/${technician.id}',
                extra: technician.fullName,
              );
              if (context.mounted) context.read<TechniciansState>().load();
            },
          ),
          HeroAction(
            icon: Icons.schedule,
            label: 'Horario',
            onTap: () => context.push(
              '/technicians/${technician.id}/schedule',
              extra: technician.fullName,
            ),
          ),
          HeroAction(
            icon: Icons.beach_access_outlined,
            label: 'Fuera de la oficina',
            onTap: () async {
              await context.push(
                '/technicians/${technician.id}/time-off',
                extra: technician.fullName,
              );
              if (context.mounted) context.read<TechniciansState>().load();
            },
          ),
          HeroAction(
            icon: Icons.pin_drop_outlined,
            label: 'Visitas',
            onTap: () => context.push(
              '/technicians/${technician.id}/visits',
              extra: technician.fullName,
            ),
          ),
        ],
      ),
    );
  }
}
