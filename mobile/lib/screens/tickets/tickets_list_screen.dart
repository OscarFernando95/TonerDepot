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
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/list_search_field.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import 'ticket_create_sheet.dart';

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
    final canCreate = auth.currentUser?.clientId != null || auth.hasAnyRole(RoleNames.staffRoles);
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
          if (state.tickets.isEmpty) {
            return const PlaceholderScreen(
              title: 'Sin tickets',
              message: 'No hay tickets para mostrar todavía.',
            );
          }
          final shown = state.filtered;
          return RefreshIndicator(
            onRefresh: state.load,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: shown.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _TicketFilters(state: state, shownCount: shown.length);
                }
                return _TicketListItem(ticket: shown[index - 1]);
              },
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
  const _TicketListItem({required this.ticket});

  final ServiceTicket ticket;

  @override
  Widget build(BuildContext context) {
    return ClayCard(
      onTap: () => context.push('/tickets/${ticket.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: Icons.confirmation_number_outlined,
                color: StatusLabels.priorityColor(ticket.priority),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ticket.clientName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              StatusChip.priority(ticket.priority),
              if (ticket.attendingTechnicianName == null) ...[
                const SizedBox(width: 6),
                StatusChip(value: ticket.status),
              ],
            ],
          ),
          if (ticket.attendingTechnicianName != null)
            Text(
              'Atención en curso | ${ticket.attendingTechnicianName}',
              style: const TextStyle(
                color: AppColors.signalBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 4),
          Text(
            ticket.clientLocationName,
            style: const TextStyle(color: AppColors.inkSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            ticket.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (ticket.technicianName != null) ...[
            const SizedBox(height: 4),
            Text(
              'Técnico: ${ticket.technicianName}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.inkSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
