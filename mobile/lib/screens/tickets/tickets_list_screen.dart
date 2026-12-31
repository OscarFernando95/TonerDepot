import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/role_names.dart';
import '../../models/service_ticket.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';
import '../../state/tickets_list_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/date_only.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/machine_bits.dart';
import '../../widgets/work_card_frame.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/list_search_field.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import 'ticket_create_sheet.dart';
import '../../widgets/view_mode_toggle.dart';

/// Lista de tickets para Cliente/Administrador/Coordinador/Técnico — espejo
/// de TicketsListView.vue. El FAB de crear aparece para Cliente (reporta
/// sobre su propia sede) y para Staff (elige cliente+sede+activo, con
/// creación rápida de cliente).
class TicketsListScreen extends StatelessWidget {
  const TicketsListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => TicketsListState(ApiClient.instance)..load(),
      child: const _TicketsListBody(),
    );
  }
}

class _TicketsListBody extends StatelessWidget {
  const _TicketsListBody();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final canCreate =
        auth.currentUser?.clientId != null ||
        auth.hasAnyRole(RoleNames.staffRoles);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () async {
                final created = await TicketCreateSheet.show(context);
                if (created == true && context.mounted) {
                  context.read<TicketsListState>().load();
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Reportar'),
            )
          : null,
      body: Consumer<TicketsListState>(
        builder: (context, state, _) {
          if (state.loading && state.tickets.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.error != null && state.tickets.isEmpty) {
            return PlaceholderScreen.error(state.error!);
          }
          if (state.tickets.isEmpty) {
            return const PlaceholderScreen(
              title: 'Sin tickets',
              message: 'No hay tickets para mostrar todavía.',
            );
          }
          final shown = state.filtered;
          return ViewModeBuilder(
            screen: 'tickets',
            builder: (context, compact, toggle) => RefreshIndicator(
              onRefresh: state.load,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: shown.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _TicketFilters(state: state, shownCount: shown.length),
                        ViewModeButton(compact: compact, onPressed: toggle),
                      ],
                    );
                  }
                  return _TicketListItem(
                    ticket: shown[index - 1],
                    compact: compact,
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Buscador y filtros de la lista (espejo de los de TicketsListView.vue): texto, estado y prioridad.
class _TicketFilters extends StatelessWidget {
  const _TicketFilters({required this.state, required this.shownCount});

  final TicketsListState state;
  final int shownCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListSearchField(
            hint: 'Buscar por descripción, sede o serie',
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
                  for (final e in StatusLabels.ticket.entries) (e.key, e.value),
                ],
                allLabel: 'Todos',
                onChanged: state.setStatusFilter,
              ),
              ListFilterDropdown(
                label: 'Prioridad',
                value: state.priorityFilter,
                options: [
                  for (final e in StatusLabels.priority.entries)
                    (e.key, e.value),
                ],
                allLabel: 'Todas',
                onChanged: state.setPriorityFilter,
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
          if (shownCount == 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text('Ningún ticket coincide con los filtros.'),
              ),
            ),
        ],
      ),
    );
  }
}

class _TicketListItem extends StatelessWidget {
  const _TicketListItem({required this.ticket, required this.compact});

  final ServiceTicket ticket;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isClient = context.read<AuthState>().hasRole(RoleNames.cliente);
    // El cliente ya sabe quién es: para él el título es el equipo; el personal necesita ver el cliente.
    final equipment = ticket.isExternal
        ? ticket.clientName
        : '${ticket.assetBrandName ?? ''} ${ticket.assetModel ?? ''}'.trim();
    final place = isClient
        ? ticket.clientLocationName
        : '${ticket.clientName} — ${ticket.clientLocationName}';
    final where = [
      ticket.cityName,
      ticket.assetArea,
    ].whereType<String>().where((e) => e.isNotEmpty).join(' · ');
    final created = DateTime.tryParse(ticket.createdAt);
    if (compact) {
      return CompactRow(
        accent: StatusLabels.priorityColor(ticket.priority),
        title: equipment,
        subtitle: place,
        onTap: () => context.push('/tickets/${ticket.id}'),
        trailing: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            StatusChip.priority(ticket.priority),
            StatusChip(value: ticket.status),
          ],
        ),
      );
    }
    return WorkCardFrame(
      accent: StatusLabels.priorityColor(ticket.priority),
      onTap: () => context.push('/tickets/${ticket.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: Icons.confirmation_number_outlined,
                color: StatusLabels.priorityColor(ticket.priority),
                size: 40,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      equipment,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    if (!ticket.isExternal && ticket.assetSerialNumber != null)
                      Text(
                        'Serie ${ticket.assetSerialNumber}',
                        style: const TextStyle(
                          color: AppColors.inkSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.neutral),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusChip.priority(ticket.priority),
              if (ticket.attendingTechnicianName == null)
                StatusChip(value: ticket.status)
              else
                WorkChip(
                  icon: Icons.engineering_outlined,
                  label:
                      'Atención en curso | ${ticket.attendingTechnicianName}',
                  color: AppColors.signalBlue,
                ),
            ],
          ),
          MachineInfoLine(icon: Icons.business_outlined, text: place),
          if (where.isNotEmpty)
            MachineInfoLine(icon: Icons.place_outlined, text: where),
          MachineInfoLine(
            icon: Icons.person_outline,
            text: ticket.technicianName != null
                ? 'Técnico: ${ticket.technicianName}'
                : 'Aún sin técnico asignado',
          ),
          if (!isClient && created != null)
            MachineInfoLine(
              icon: Icons.schedule_outlined,
              text: 'Creado ${formatDateTimeShort(created.toLocal())}',
            ),
          const SizedBox(height: 10),
          WorkCallout(ticket.description),
          if (!isClient && ticket.requiredParts.isNotEmpty) ...[
            const SizedBox(height: 8),
            WorkCallout(
              'Piezas obligatorias:\n${ticket.requiredPartsBullets}',
              highlight: true,
            ),
          ],
        ],
      ),
    );
  }
}
