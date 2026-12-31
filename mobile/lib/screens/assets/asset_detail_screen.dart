import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:provider/provider.dart';

import '../../models/counter_rules.dart';
import '../../models/asset.dart';
import '../../models/asset_brand.dart';
import '../../models/asset_model.dart';
import '../../models/client.dart';
import '../../models/client_location.dart';
import '../../models/role_names.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../services/asset_brand_api.dart';
import '../../services/asset_model_api.dart';
import '../../services/client_api.dart';
import '../../services/client_location_api.dart';
import '../../state/asset_detail_state.dart';
import '../../state/auth_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/record_card.dart' show counterLabel;
import '../../widgets/clay_surface.dart';
import '../../widgets/rental_retirement_badge.dart';
import '../../widgets/evidence_gallery.dart';
import '../../widgets/maintenance_choice_dialog.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/app_feedback.dart';
import '../common/placeholder_screen.dart';

/// Detalle de activo — Administrador/Coordinador (única puerta de entrada es
/// el destino "Activos" del drawer, roles: staffRoles). La sección de
/// lecturas de contador es espejo de AssetDetailView.vue, igual que el
/// historial de estados que ya vivía acá.
class AssetDetailScreen extends StatelessWidget {
  const AssetDetailScreen({super.key, required this.assetId});

  final String assetId;

  @override
  Widget build(BuildContext context) {
    final isStaff = context.read<AuthState>().hasAnyRole(RoleNames.staffRoles);
    return ChangeNotifierProvider(
      create: (_) =>
          AssetDetailState(ApiClient.instance, assetId, isStaff: isStaff)
            ..load(),
      child: Scaffold(
        appBar: AppBar(
          title: const ScreenTitle(
            icon: Icons.print_outlined,
            title: 'Activo',
            subtitle: 'Ficha del equipo',
          ),
        ),
        body: const _AssetDetailBody(),
      ),
    );
  }
}

class _AssetDetailBody extends StatelessWidget {
  const _AssetDetailBody();

  String _formatDate(String iso) => iso.split('T').first;

  Future<void> _showRequestMaintenanceDialog(
    BuildContext context,
    AssetDetailState state,
  ) async {
    final choice = await showMaintenanceChoiceDialog(
      context,
      title: 'Pedir mantenimiento',
      confirmLabel: 'Pedir',
      initialGeneral: true,
    );
    if (choice == null) return;

    await waitForDialogExit();
    if (!context.mounted) return;

    final error = await state.requestMaintenance(
      includesGeneral: choice.general,
      includesUnits: choice.units,
      includesConsumables: choice.consumables,
      reason: choice.reason,
    );
    if (!context.mounted) return;
    final order = state.lastRequestedOrder;
    ScaffoldMessenger.of(context).showSnackBar(
      appResultSnackBar(
        error,
        (order?.technicianName != null
            ? 'Mantenimiento pedido y asignado a ${order!.technicianName}.'
            : 'Mantenimiento pedido; queda pendiente de técnico.'),
      ),
    );
  }

  Future<void> _showEditDialog(
    BuildContext context,
    AssetDetailState state,
  ) async {
    final asset = state.asset!;
    List<AssetBrand> brands = [];
    List<AssetModel> models = [];
    String? brandId;
    String? modelId = asset.assetModelId;
    String type = asset.type;
    final serialController = TextEditingController(text: asset.serialNumber);
    bool loading = true;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          if (loading) {
            AssetBrandApi(ApiClient.instance).list().then((loaded) async {
              brands = loaded;
              // Preseleccionar la marca actual buscando por nombre — Asset
              // no trae assetBrandId, solo el nombre ya resuelto.
              final current = loaded.where(
                (b) => b.name == asset.assetBrandName,
              );
              if (current.isNotEmpty) {
                brandId = current.first.id;
                models = await AssetModelApi(ApiClient.instance)
                    .listForBrand(brandId!);
              }
              setDialogState(() => loading = false);
            });
            return const AlertDialog(
              content: SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          return AlertDialog(
            title: const Text('Editar activo'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: brandId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Marca *'),
                      items: [
                        for (final b in brands)
                          DropdownMenuItem(value: b.id, child: Text(b.name)),
                      ],
                      onChanged: (value) async {
                        final newModels = value == null
                            ? <AssetModel>[]
                            : await AssetModelApi(ApiClient.instance)
                                  .listForBrand(value);
                        setDialogState(() {
                          brandId = value;
                          modelId = null;
                          models = newModels;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: modelId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Modelo *'),
                      items: [
                        for (final m in models)
                          DropdownMenuItem(value: m.id, child: Text(m.name)),
                      ],
                      onChanged: brandId == null
                          ? null
                          : (value) => setDialogState(() => modelId = value),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: serialController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Número de serie *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Tipo'),
                      items: const [
                        DropdownMenuItem(
                          value: 'Impresora',
                          child: Text('Impresora'),
                        ),
                        DropdownMenuItem(
                          value: 'ComputoEquipo',
                          child: Text('ComputoEquipo'),
                        ),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => type = value ?? 'Impresora'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed:
                    modelId == null || serialController.text.trim().isEmpty
                    ? null
                    : () async {
                        Navigator.of(dialogContext).pop();
                        await waitForDialogExit();
                        if (!context.mounted) return;
                        final error = await state.updateAsset(
                          assetModelId: modelId!,
                          serialNumber: serialController.text.trim(),
                          type: type,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            appResultSnackBar(error, 'Activo actualizado.'),
                          );
                        }
                      },
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showChangeStatusDialog(
    BuildContext context,
    AssetDetailState state,
  ) async {
    final asset = state.asset!;
    final allowed = Asset.allowedTransitions[asset.lifecycleStatus] ?? [];
    if (allowed.isEmpty) return;

    String newStatus = allowed.first;
    List<Client> clients = [];
    List<ClientLocation> locations = [];
    String? clientId;
    String? clientLocationId;
    final areaController = TextEditingController();
    final notesController = TextEditingController();
    bool needsLocation =
        newStatus == 'Instalado' || newStatus == 'PendienteInstalacion';
    bool loadingClients = needsLocation;

    if (needsLocation) {
      clients = await ClientApi(ApiClient.instance).list();
      if (!context.mounted) return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Cambiar estado'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: newStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Nuevo estado',
                    ),
                    items: [
                      for (final s in allowed)
                        DropdownMenuItem(
                          value: s,
                          child: Text((StatusLabels.assetLifecycle[s] ?? s)),
                        ),
                    ],
                    onChanged: (value) async {
                      final requiresLocation =
                          value == 'Instalado' ||
                          value == 'PendienteInstalacion';
                      if (requiresLocation && clients.isEmpty) {
                        setDialogState(() => loadingClients = true);
                        clients = await ClientApi(ApiClient.instance).list();
                      }
                      setDialogState(() {
                        newStatus = value ?? newStatus;
                        needsLocation = requiresLocation;
                        loadingClients = false;
                        clientId = null;
                        clientLocationId = null;
                        locations = [];
                      });
                    },
                  ),
                  if (needsLocation) ...[
                    const SizedBox(height: 12),
                    if (loadingClients)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: LinearProgressIndicator(),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: clientId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Cliente *',
                        ),
                        items: [
                          for (final c in clients)
                            DropdownMenuItem(value: c.id, child: Text(c.name)),
                        ],
                        onChanged: (value) async {
                          final newLocations = value == null
                              ? <ClientLocation>[]
                              : await ClientLocationApi(ApiClient.instance)
                                    .listForClient(value);
                          setDialogState(() {
                            clientId = value;
                            clientLocationId = null;
                            locations = newLocations;
                          });
                        },
                      ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: clientLocationId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Sede *'),
                      items: [
                        for (final l in locations)
                          DropdownMenuItem(
                            value: l.id,
                            child: Text(
                              '${l.name} — ${l.cityName}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: clientId == null
                          ? null
                          : (value) =>
                                setDialogState(() => clientLocationId = value),
                    ),
                    if (newStatus == 'Instalado') ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: areaController,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(labelText: 'Área *'),
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesController,
                    decoration: const InputDecoration(
                      labelText: 'Notas (opcional)',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed:
                  needsLocation &&
                      (clientLocationId == null ||
                          (newStatus == 'Instalado' &&
                              areaController.text.trim().isEmpty))
                  ? null
                  : () async {
                      Navigator.of(dialogContext).pop();
                      await waitForDialogExit();
                      if (!context.mounted) return;
                      final error = await state.changeStatus(
                        newStatus: newStatus,
                        clientLocationId: clientLocationId,
                        area: newStatus == 'Instalado'
                            ? areaController.text.trim()
                            : null,
                        notes: notesController.text.trim().isEmpty
                            ? null
                            : notesController.text.trim(),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          appResultSnackBar(error, 'Estado actualizado.'),
                        );
                      }
                    },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
  }

  /// Bottom sheet para registrar una lectura — un solo campo entero, con el
  /// último valor como hint (mismo patrón visual que meter_readings_screen.dart,
  /// pero acá el contador es `int` puro: el backend usa `long` y no acepta
  /// fracción).
  Future<void> _openRegisterMeterReadingSheet(
    BuildContext context,
    AssetDetailState state,
  ) async {
    final asset = state.asset!;
    final counterController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.claySurface,
      shape: const RoundedRectangleBorder(),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(sheetContext).viewInsets.bottom +
                MediaQuery.of(sheetContext).padding.bottom +
                20,
          ),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Registrar lectura',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                  if (asset.lastMeterReading != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Último contador registrado: ${asset.lastMeterReading}',
                        style: const TextStyle(color: AppColors.inkSecondary)
                            .merge(AppTextStyles.tabularNumber),
                      ),
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: counterController,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: false,
                    ),
                    style: AppTextStyles.tabularNumber,
                    decoration: InputDecoration(
                      labelText: 'Valor del contador',
                      helperText: lastCounterText(asset.lastMeterReading),
                      helperMaxLines: 2,
                    ),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    validator: (v) {
                      final value = int.tryParse(v ?? '');
                      if (value == null) {
                        return 'Ingresa un número entero válido.';
                      }
                      if (asset.lastMeterReading != null &&
                          value < asset.lastMeterReading!) {
                        return 'No puede ser menor al último registrado.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: counterController,
                      builder: (_, text, _) => FilledButton(
                        onPressed:
                            isCounterBelowLast(
                              text.text,
                              asset.lastMeterReading,
                            )
                            ? null
                            : () {
                                if (formKey.currentState!.validate()) {
                                  Navigator.of(sheetContext).pop(true);
                                }
                              },
                        child: const Text('Registrar'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (confirmed == true && context.mounted) {
      final value = int.parse(counterController.text.trim());
      final error = await state.addMeterReading(value);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(appResultSnackBar(error, 'Lectura registrada.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AssetDetailState>(
      builder: (context, state, _) {
        if (state.loading && state.asset == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.asset == null) {
          return PlaceholderScreen.error(state.error!);
        }
        final asset = state.asset!;
        final canChangeStatus =
            (Asset.allowedTransitions[asset.lifecycleStatus] ?? []).isNotEmpty;
        return RefreshIndicator(
          onRefresh: state.load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              HeroCard(
                icon: Icons.print_outlined,
                title: '${asset.assetBrandName} ${asset.model}',
                subtitle: '${asset.type} · Serie ${asset.serialNumber}',
                accent: StatusLabels.assetLifecycleColor(asset.lifecycleStatus),
                chips: [StatusChip.assetLifecycle(asset.lifecycleStatus)],
                body: [
                  if (asset.currentClientName != null)
                    FactRow(
                      icon: Icons.business_outlined,
                      label: asset.currentClientName!,
                      value:
                          '${asset.currentClientLocationName}${asset.cityName != null ? ' (${asset.cityName})' : ''}',
                    ),
                  if (asset.area != null)
                    FactRow(
                      icon: Icons.meeting_room_outlined,
                      label: 'Área',
                      value: asset.area!,
                    ),
                  FactRow(
                    icon: Icons.speed_outlined,
                    label: 'Último contador',
                    value: asset.lastMeterReading == null
                        ? 'Sin lecturas'
                        : counterLabel(asset.lastMeterReading),
                  ),
                  if (asset.rentalRetirementAlert != null) ...[
                    const SizedBox(height: 8),
                    RentalRetirementBadge(alert: asset.rentalRetirementAlert),
                  ],
                ],
                actions: [
                  HeroAction(
                    icon: Icons.edit_outlined,
                    label: 'Editar',
                    primary: true,
                    onTap: state.busyWithAction
                        ? null
                        : () => _showEditDialog(context, state),
                  ),
                  if (canChangeStatus)
                    HeroAction(
                      icon: Icons.sync_alt,
                      label: 'Cambiar estado',
                      onTap: state.busyWithAction
                          ? null
                          : () => _showChangeStatusDialog(context, state),
                    ),
                  if (state.isStaff && asset.lifecycleStatus == 'Instalado')
                    HeroAction(
                      icon: Icons.build_outlined,
                      label: 'Pedir mantenimiento',
                      onTap: state.busyWithAction
                          ? null
                          : () => _showRequestMaintenanceDialog(context, state),
                    ),
                ],
              ),
              SectionHeader(
                icon: Icons.history,
                title: 'Historial de estados',
                count: state.statusHistory.length,
              ),
              if (state.statusHistory.isEmpty)
                const EmptyHint(
                  icon: Icons.history_toggle_off,
                  text: 'Sin cambios de estado registrados.',
                )
              else
                for (final log in state.statusHistory)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ClaySurface(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FactRow(
                            icon: Icons.sync_alt,
                            color: StatusLabels.assetLifecycleColor(
                              log.newStatus,
                            ),
                            label:
                                '${_formatDate(log.changedAt)}${log.changedByUserName != null ? ' · ${log.changedByUserName}' : ''}',
                            value:
                                '${StatusLabels.assetLifecycle[log.previousStatus] ?? log.previousStatus} → ${StatusLabels.assetLifecycle[log.newStatus] ?? log.newStatus}',
                          ),
                          if (log.notes != null)
                            NoteBox(
                              icon: Icons.notes,
                              color: AppColors.neutral,
                              text: log.notes!,
                            ),
                        ],
                      ),
                    ),
                  ),
              if (state.isStaff) ...[
                const SectionHeader(
                  icon: Icons.photo_library_outlined,
                  title: 'Evidencia de la instalación',
                ),
                ClaySurface(child: EvidenceGallery(assetId: asset.id)),
                SectionHeader(
                  icon: Icons.speed_outlined,
                  title: 'Lecturas de contador',
                  count: state.meterReadings.length,
                  actionLabel: 'Registrar',
                  onAction: state.busyWithAction
                      ? null
                      : () => _openRegisterMeterReadingSheet(context, state),
                ),
                if (state.meterReadings.isEmpty)
                  const EmptyHint(
                    icon: Icons.speed_outlined,
                    text: 'Sin lecturas de contador registradas.',
                  )
                else
                  for (final reading in state.meterReadings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ClaySurface(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: FactRow(
                          icon: Icons.speed_outlined,
                          label:
                              '${_formatDate(reading.readingDate)}${reading.registeredByUserName != null ? ' · ${reading.registeredByUserName}' : ''}',
                          value: counterLabel(reading.counterValue),
                        ),
                      ),
                    ),
              ],
            ],
          ),
        );
      },
    );
  }
}
