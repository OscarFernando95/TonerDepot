import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/client.dart';
import '../../services/api_client.dart';
import '../../state/clients_list_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/record_card.dart';
import '../../widgets/view_mode_toggle.dart';

/// Espejo de ClientsListView.vue — incluye el filtro por ciudad
/// (client-side sobre lo ya cargado, igual que la web).
class ClientsListScreen extends StatelessWidget {
  const ClientsListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ClientsListState(ApiClient.instance)..load(),
      // Builder para que el `context` de abajo (FAB incluido) sí vea el
      // ClientsListState que se acaba de crear — el `context` del propio
      // build() de este StatelessWidget es su ancestro, no su descendiente.
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              final created = await context.push<Client>('/clients/new');
              if (created != null && context.mounted) {
                context.read<ClientsListState>().load();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Cliente'),
          ),
          body: Consumer<ClientsListState>(
            builder: (context, state, _) {
              if (state.loading && state.clients.isEmpty) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state.error != null && state.clients.isEmpty) {
                return PlaceholderScreen.error(state.error!);
              }
              if (state.clients.isEmpty) {
                return const PlaceholderScreen(
                  title: 'Sin clientes',
                  message: 'Todavía no hay clientes registrados.',
                );
              }
              final clients = state.filtered;
              return ViewModeBuilder(
                screen: 'clients',
                builder: (context, compact, toggle) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ListFilterDropdown(
                              label: 'Ciudad',
                              value: state.cityFilter,
                              options: [
                                for (final c in state.cityOptions) (c, c),
                              ],
                              onChanged: state.setCityFilter,
                            ),
                          ],
                        ),
                      ),
                    ),
                    ViewModeBar(compact: compact, onPressed: toggle),
                    Expanded(
                      child: clients.isEmpty
                          ? const PlaceholderScreen(
                              title: 'Sin clientes',
                              message: 'No hay clientes en esa ciudad.',
                            )
                          : RefreshIndicator(
                              onRefresh: state.load,
                              child: ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  96,
                                ),
                                itemCount: clients.length,
                                itemBuilder: (context, index) => _ClientItem(
                                  client: clients[index],
                                  compact: compact,
                                ),
                              ),
                            ),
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
}

class _ClientItem extends StatelessWidget {
  const _ClientItem({required this.client, required this.compact});

  final Client client;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    void open() => context.push('/clients/${client.id}');
    if (compact) {
      return CompactRow(
        accent: client.isActive ? AppColors.signalBlue : AppColors.neutral,
        title: client.name,
        subtitle: [
          '${client.locationCount} sede(s)',
          if (client.cityNames.isNotEmpty) client.cityNames.join(', '),
          if (client.supportCoverage == 'Continuo24x7') 'Soporte 24/7',
        ].join(' · '),
        trailing: StatusChip.activeState(client.isActive),
        onTap: open,
      );
    }
    return RecordCard(
      onTap: open,
      icon: Icons.business_outlined,
      accent: client.isActive ? AppColors.signalBlue : AppColors.neutral,
      title: client.name,
      subtitle: [
        client.isContractClient ? 'Contrato' : 'Externo',
        if (client.taxId != null) 'NIT ${client.taxId}',
      ].join(' · '),
      status: StatusChip.activeState(client.isActive),
      lines: [
        if (client.cityNames.isNotEmpty)
          (Icons.place_outlined, client.cityNames.join(', ')),
        if (client.supportCoverage == 'Continuo24x7')
          (Icons.support_agent_outlined, 'Soporte 24/7'),
      ],
      metricIcon: Icons.store_outlined,
      metricLabel: 'Sedes',
      metricValue: '${client.locationCount}',
    );
  }
}
