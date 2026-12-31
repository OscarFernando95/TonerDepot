import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/contract.dart';
import '../../services/api_client.dart';
import '../../state/contracts_list_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/list_filter_dropdown.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/record_card.dart';
import '../../widgets/view_mode_toggle.dart';

/// Espejo de ContractsListView.vue — GET /contracts no tiene filtros
/// server-side, igual patrón que Activos: pagina de verdad y filtra estado
/// + ciudad + cliente client-side. ContractsListView.vue no tiene toggle de
/// agrupación por ciudad, así que esta pantalla solo recibe el pulido visual
/// "Clay elevado" (insignia de ícono por estado), no agrupación.
class ContractsListScreen extends StatelessWidget {
  const ContractsListScreen({super.key});

  static const _statuses = ['Activo', 'Vencido', 'Cancelado'];

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ContractsListState(ApiClient.instance)..load(),
      // Builder para que el `context` de abajo (FAB incluido) sí vea el
      // ContractsListState que se acaba de crear.
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () async {
              final created = await context.push<bool>('/contracts/new');
              if (created == true && context.mounted) {
                context.read<ContractsListState>().load();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Contrato'),
          ),
          body: Consumer<ContractsListState>(
            builder: (context, state, _) {
              return ViewModeBuilder(
                screen: 'contracts',
                builder: (context, compact, toggle) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ClayChoiceChip(
                            label: const Text('Todos'),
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
                        ],
                      ),
                    ),
                    ViewModeBar(compact: compact, onPressed: toggle),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          if (state.loading && state.contracts.isEmpty) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (state.error != null && state.contracts.isEmpty) {
                            return PlaceholderScreen.error(state.error!);
                          }
                          final contracts = state.filtered;
                          if (contracts.isEmpty) {
                            return const PlaceholderScreen(
                              title: 'Sin contratos',
                              message: 'No hay contratos que coincidan con el filtro.',
                            );
                          }
                          return RefreshIndicator(
                            onRefresh: state.load,
                            child: NotificationListener<ScrollNotification>(
                              onNotification: (notification) {
                                if (notification.metrics.pixels >=
                                    notification.metrics.maxScrollExtent -
                                        200) {
                                  state.loadMore();
                                }
                                return false;
                              },
                              child: ListView.builder(
                                // 96 abajo, no 16: deja espacio para que el FAB
                                // "+ Contrato" no quede montado sobre la última
                                // tarjeta (mismo criterio que ClientsListScreen).
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  96,
                                ),
                                itemCount:
                                    contracts.length + (state.hasMore ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= contracts.length) {
                                    return const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      child: Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    );
                                  }
                                  return _ContractItem(
                                    compact: compact,
                                    contract: contracts[index],
                                  );
                                },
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
        ),
      ),
    );
  }
}

class _ContractItem extends StatelessWidget {
  const _ContractItem({required this.contract, required this.compact});

  final Contract contract;
  final bool compact;

  String _formatDate(String iso) => iso.split('T').first;

  /// Activo=azul señal, Vencido=ámbar, Cancelado=neutral.
  Color get _statusColor {
    switch (contract.status) {
      case 'Activo':
        return AppColors.signalBlue;
      case 'Vencido':
        return AppColors.signalAmber;
      default:
        return AppColors.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    void open() => context.push('/contracts/${contract.id}');
    if (compact) {
      return CompactRow(
        accent: _statusColor,
        title: contract.clientName,
        subtitle:
            '${contract.assetCount} equipo(s) · desde ${_formatDate(contract.startDate)}',
        trailing: StatusChip.contract(contract.status),
        onTap: open,
      );
    }
    return RecordCard(
      onTap: open,
      icon: Icons.description_outlined,
      accent: _statusColor,
      title: contract.clientName,
      status: StatusChip.contract(contract.status),
      lines: [
        (
          Icons.event_outlined,
          'Vigencia ${_formatDate(contract.startDate)}${contract.endDate != null ? ' a ${_formatDate(contract.endDate!)}' : ' (sin fecha de fin)'}',
        ),
        if (contract.cityNames.isNotEmpty)
          (Icons.place_outlined, contract.cityNames.join(', ')),
      ],
      metricIcon: Icons.print_outlined,
      metricLabel: 'Equipos',
      metricValue: '${contract.assetCount}',
    );
  }
}
