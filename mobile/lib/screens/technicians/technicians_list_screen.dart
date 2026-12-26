import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../models/technician.dart';
import '../../services/api_client.dart';
import '../../state/part_requests_state.dart';
import '../../state/technicians_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/part_request_card.dart';
import '../../utils/date_only.dart';
import '../../widgets/status_chip.dart';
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
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    state.error!,
                    style: const TextStyle(color: AppColors.signalRed),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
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
    return ClayCard(
      onTap: () => context.push(
        '/technicians/${technician.id}',
        extra: technician.fullName,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: Icons.engineering_outlined,
                color: _statusColor,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  technician.fullName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              StatusChip.technicianStatus(technician.status),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              StatusChip.availability(
                technician.timeOffUntil != null
                    ? 'timeOff'
                    : (technician.isWorkingNow ? 'working' : 'offHours'),
              ),
              if (technician.timeOffUntil != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'hasta ${formatDateTimeShort(technician.timeOffUntil!)}',
                    style: const TextStyle(
                      color: AppColors.inkSecondary,
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
          if (technician.phone != null) ...[
            const SizedBox(height: 4),
            Text(
              technician.phone!,
              style: const TextStyle(color: AppColors.inkSecondary),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.map_outlined,
                size: 16,
                color: AppColors.signalBlue,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  technician.zoneNames.isEmpty
                      ? 'Sin zona'
                      : technician.zoneNames.join(', '),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            technician.coverageCityNames.isEmpty
                ? 'Sin municipios de cobertura'
                : technician.coverageCityNames.join(', '),
            style: const TextStyle(color: AppColors.inkSecondary, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Wrap(
            children: [
              TextButton.icon(
                onPressed: () => context.push(
                  '/technicians/${technician.id}/schedule',
                  extra: technician.fullName,
                ),
                icon: const Icon(Icons.schedule, size: 18),
                label: const Text('Horario'),
              ),
              TextButton.icon(
                onPressed: () async {
                  await context.push(
                    '/technicians/${technician.id}/time-off',
                    extra: technician.fullName,
                  );
                  if (context.mounted) context.read<TechniciansState>().load();
                },
                icon: const Icon(Icons.beach_access_outlined, size: 18),
                label: const Text('Fuera de la oficina'),
              ),
              TextButton.icon(
                onPressed: () => context.push(
                  '/technicians/${technician.id}/visits',
                  extra: technician.fullName,
                ),
                icon: const Icon(Icons.pin_drop_outlined, size: 18),
                label: const Text('Visitas'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
