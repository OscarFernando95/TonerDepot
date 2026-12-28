import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:provider/provider.dart';

import '../../models/counter_rules.dart';
import '../../models/assignment_history.dart';
import '../../models/maintenance_order.dart';
import '../../models/maintenance_thread_text.dart';
import '../../models/role_names.dart';
import '../../models/status_labels.dart';
import '../../models/technician.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';
import '../../state/maintenance_order_detail_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_date_field.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/evidence_gallery.dart';
import '../../widgets/maintenance_order_thread.dart';
import '../../widgets/maintenance_schedule_picker.dart';
import '../../widgets/machine_info_panel.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/app_feedback.dart';
import '../common/placeholder_screen.dart';

/// Detalle de orden de mantenimiento — Coordinador/Administrador. Espejo de
/// MaintenanceOrderDetailView.vue: asignar/completar/cancelar solo visibles
/// cuando `order.canManage` (Pendiente/Asignada), igual que la web. El
/// historial de asignación también es espejo de esa vista (tabla técnico/
/// tipo/asignado por/fecha/motivo), StaffRoles únicamente.
class MaintenanceOrderDetailScreen extends StatelessWidget {
  const MaintenanceOrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context) {
    final isStaff = context.read<AuthState>().hasAnyRole(RoleNames.staffRoles);
    return ChangeNotifierProvider(
      create: (_) => MaintenanceOrderDetailState(
        ApiClient.instance,
        orderId,
        isStaff: isStaff,
      )..load(),
      child: Scaffold(
        appBar: AppBar(
          title: const ScreenTitle(
            icon: Icons.build_outlined,
            title: 'Orden de mantenimiento',
            subtitle: 'Detalle y seguimiento',
          ),
        ),
        body: const _OrderDetailBody(),
      ),
    );
  }
}

class _OrderDetailBody extends StatelessWidget {
  const _OrderDetailBody();

  Future<void> _showAssignDialog(
    BuildContext context,
    MaintenanceOrderDetailState state,
  ) async {
    String? technicianId;
    final reasonController = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Asignar técnico'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: technicianId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Técnico'),
                  items: [
                    for (final Technician tech in state.technicians)
                      DropdownMenuItem(
                        value: tech.id,
                        child: Text(
                          tech.fullName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => technicianId = value),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  decoration: const InputDecoration(
                    labelText: 'Motivo (opcional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: technicianId == null
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Asignar'),
            ),
          ],
        ),
      ),
    );
    if (result == true && technicianId != null && context.mounted) {
      final error = await state.assign(
        technicianId!,
        reason: reasonController.text.trim().isEmpty
            ? null
            : reasonController.text.trim(),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(appResultSnackBar(error, 'Técnico asignado.'));
      }
    }
  }

  Future<void> _showCompleteDialog(
    BuildContext context,
    MaintenanceOrderDetailState state,
  ) async {
    // Precargado con el último contador registrado de la máquina.
    final counterController = TextEditingController(
      text: state.order?.lastMeterReading?.toString() ?? '',
    );
    DateTime? readingDate = DateTime.now();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Completar orden'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: counterController,
                keyboardType: TextInputType.number,
                onChanged: (_) => setDialogState(() {}),
                decoration: InputDecoration(
                  labelText: 'Lectura de contador',
                  helperText: lastCounterText(state.order?.lastMeterReading),
                  helperMaxLines: 2,
                  errorText: counterError(
                    counterController.text,
                    state.order?.lastMeterReading,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ClayDateField(
                label: 'Fecha',
                value:
                    '${readingDate!.day}/${readingDate!.month}/${readingDate!.year}',
                onTap: () async {
                  final picked = await showDatePicker(
                    context: dialogContext,
                    initialDate: readingDate!,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) {
                    setDialogState(() => readingDate = picked);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed:
                  int.tryParse(counterController.text.trim()) == null ||
                      isCounterBelowLast(
                        counterController.text,
                        state.order?.lastMeterReading,
                      )
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Completar'),
            ),
          ],
        ),
      ),
    );
    if (result == true && context.mounted) {
      final error = await state.complete(
        int.parse(counterController.text.trim()),
        readingDate,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(appResultSnackBar(error, 'Orden completada.'));
      }
    }
  }

  Future<void> _handleSchedule(
    BuildContext context,
    MaintenanceOrderDetailState state,
    MaintenanceOrder order,
  ) async {
    final chosen = await pickMaintenanceSchedule(
      context,
      current: order.plannedAt,
    );
    if (chosen == null || !context.mounted) return;
    final error = await state.schedule(chosen);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(appResultSnackBar(error, 'Mantenimiento programado.'));
    }
  }

  void _openThread(BuildContext context, MaintenanceOrder order) {
    // El Técnico con la visita en curso solo lee; el Staff puede comentar mientras la orden siga abierta.
    final techInProgress =
        !context.read<MaintenanceOrderDetailState>().isStaff &&
        order.status == 'EnProceso';
    MaintenanceOrderThreadSheet.show(
      context,
      orderId: order.id,
      title: '${order.assetBrandName} ${order.assetModel}',
      readOnly: order.isThreadReadOnly || techInProgress,
      readOnlyNote: techInProgress
          ? 'La visita ya está en curso: el hilo es de solo lectura.'
          : null,
    );
  }

  Future<void> _showCancelConfirm(
    BuildContext context,
    MaintenanceOrderDetailState state,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cancelar esta orden?'),
        content: const Text('Esta acción no se puede deshacer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sí, cancelar'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      final error = await state.cancel();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(appResultSnackBar(error, 'Orden cancelada.'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<MaintenanceOrderDetailState>(
      builder: (context, state, _) {
        if (state.loading && state.order == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.order == null) {
          return PlaceholderScreen.error(state.error!);
        }
        final order = state.order!;
        return RefreshIndicator(
          onRefresh: state.load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              HeroCard(
                icon: Icons.build_outlined,
                title: '${order.assetBrandName} ${order.assetModel}',
                subtitle: 'Serie ${order.assetSerialNumber}',
                accent: StatusLabels.colorFor(order.status),
                chips: [
                  StatusChip(value: order.status),
                  if (order.includesGeneral)
                    const _IncludeChip(label: 'Mantenimiento general'),
                  if (order.includesUnits)
                    const _IncludeChip(label: 'Unidades'),
                  if (order.includesConsumables)
                    const _IncludeChip(label: 'Insumos'),
                ],
                body: [
                  MachineInfoPanel(
                    clientName: order.clientName,
                    locationName: order.clientLocationName,
                    cityName: order.cityName,
                    area: order.assetArea,
                    lastMeterReading: order.lastMeterReading,
                  ),
                  const SizedBox(height: 8),
                  FactRow(
                    icon: Icons.event_outlined,
                    label: 'Fecha objetivo',
                    value: order.scheduledDate.split('T').first,
                  ),
                  FactRow(
                    icon: Icons.schedule,
                    label: 'Visita',
                    value: plannedLabelForStaff(order),
                  ),
                  if (order.technicianName != null)
                    FactRow(
                      icon: Icons.engineering_outlined,
                      label: 'Técnico',
                      value: order.technicianName!,
                    ),
                  if (order.completedAt != null)
                    FactRow(
                      icon: Icons.task_alt,
                      label: 'Completada',
                      value: order.completedAt!.split('T').first,
                    ),
                  if (order.description != null) ...[
                    const SizedBox(height: 8),
                    NoteBox(icon: Icons.notes, text: order.descriptionLines!),
                  ],
                  if (order.isManual) ...[
                    const SizedBox(height: 8),
                    NoteBox(
                      icon: Icons.pan_tool_alt_outlined,
                      color: AppColors.signalAmber,
                      text: order.reason != null
                          ? 'Pedida a demanda — ${order.reason}'
                          : 'Pedida a demanda',
                    ),
                  ],
                ],
                actions: [
                  if (!state.isStaff && order.canScheduleByTechnician)
                    HeroAction(
                      icon: Icons.event_outlined,
                      label: scheduleButtonLabel(order),
                      primary: true,
                      onTap: state.busyWithAction
                          ? null
                          : () => _handleSchedule(context, state, order),
                    ),
                  if (state.isStaff && order.canManage) ...[
                    HeroAction(
                      icon: Icons.person_add_alt,
                      label: 'Asignar',
                      primary: true,
                      onTap: state.busyWithAction
                          ? null
                          : () => _showAssignDialog(context, state),
                    ),
                    HeroAction(
                      icon: Icons.check_circle_outline,
                      label: 'Completar',
                      onTap: state.busyWithAction
                          ? null
                          : () => _showCompleteDialog(context, state),
                    ),
                  ],
                  HeroAction(
                    icon: Icons.chat_bubble_outline,
                    label: commentsButtonLabel(order.commentCount),
                    onTap: () => _openThread(context, order),
                  ),
                  if (state.isStaff && order.canManage)
                    HeroAction(
                      icon: Icons.cancel_outlined,
                      label: 'Cancelar orden',
                      danger: true,
                      onTap: state.busyWithAction
                          ? null
                          : () => _showCancelConfirm(context, state),
                    ),
                ],
              ),
              if (order.resolutionNotes != null) ...[
                const SectionHeader(
                  icon: Icons.sticky_note_2_outlined,
                  title: 'Notas del técnico',
                ),
                ClaySurface(child: Text(order.resolutionNotes!)),
              ],
              const SectionHeader(
                icon: Icons.photo_library_outlined,
                title: 'Evidencia fotográfica',
              ),
              ClaySurface(child: EvidenceGallery(orderId: order.id)),
              if (state.isStaff) ...[
                SectionHeader(
                  icon: Icons.history,
                  title: 'Historial de asignación',
                  count: state.assignmentHistory.length,
                ),
                if (state.assignmentHistory.isEmpty)
                  const EmptyHint(
                    icon: Icons.person_off_outlined,
                    text: 'Sin asignaciones registradas.',
                  )
                else
                  ClaySurface(
                    child: Column(
                      children: [
                        for (final entry in state.assignmentHistory)
                          _AssignmentHistoryRow(entry: entry),
                      ],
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

class _AssignmentHistoryRow extends StatelessWidget {
  const _AssignmentHistoryRow({required this.entry});

  final AssignmentHistory entry;

  String _formatDateTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: SizedBox(
              width: 8,
              height: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.signalBlue,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.technicianName ?? 'Sin asignar',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${entry.assignmentType == 'Manual' ? 'Manual' : 'Automático'} · '
                  '${entry.assignedByUserName ?? 'Sistema (automático)'} · '
                  '${_formatDateTime(entry.assignedAt)}',
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
                if (entry.reason != null && entry.reason!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      entry.reason!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IncludeChip extends StatelessWidget {
  const _IncludeChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.neutralSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11, color: AppColors.inkSecondary),
      ),
    );
  }
}
