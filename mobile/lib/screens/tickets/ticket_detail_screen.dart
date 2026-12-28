import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import 'package:provider/provider.dart';

import '../../models/assignment_history.dart';
import '../../models/role_names.dart';
import '../../models/service_ticket.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';
import '../../state/ticket_detail_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/evidence_gallery.dart';
import '../../widgets/machine_info_panel.dart';
import '../../widgets/required_parts_editor.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/reopen_dialog.dart';
import '../../widgets/work_card_frame.dart';
import '../common/placeholder_screen.dart';

/// Detalle de ticket — espejo de TicketDetailView.vue. Para
/// Administrador/Coordinador (RoleNames.staffRoles) agrega asignar/reasignar
/// técnico, cambiar estado e historial de asignación; Técnico y Cliente lo
/// ven en modo solo lectura (igual que en la web, donde esas acciones exigen
/// StaffRoles en el backend).
class TicketDetailScreen extends StatelessWidget {
  const TicketDetailScreen({super.key, required this.ticketId});

  final String ticketId;

  @override
  Widget build(BuildContext context) {
    final isStaff = context.read<AuthState>().hasAnyRole(RoleNames.staffRoles);
    return ChangeNotifierProvider(
      create: (_) =>
          TicketDetailState(ApiClient.instance, ticketId, isStaff: isStaff)
            ..load(),
      child: Scaffold(
        appBar: AppBar(
          title: const ScreenTitle(
            icon: Icons.confirmation_number_outlined,
            title: 'Ticket',
            subtitle: 'Detalle y seguimiento',
          ),
        ),
        body: const _TicketDetailBody(),
      ),
    );
  }
}

class _TicketDetailBody extends StatelessWidget {
  const _TicketDetailBody();

  String _formatDateTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  /// Minutos → "2 h 15 min" / "45 min" / "Menos de 1 min" (espejo de TicketDetailView.vue).
  String _formatDuration(int totalMinutes) {
    if (totalMinutes < 1) return 'Menos de 1 min';
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return '$minutes min';
    return minutes == 0 ? '$hours h' : '$hours h $minutes min';
  }

  Future<void> _openAssignSheet(
    BuildContext context,
    TicketDetailState state,
  ) async {
    String? technicianId = state.ticket?.technicianId;
    final reasonController = TextEditingController();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.claySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.ticket?.technicianId != null
                          ? 'Reasignar técnico'
                          : 'Asignar técnico',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: technicianId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Técnico *'),
                      items: [
                        for (final t in state.technicians)
                          DropdownMenuItem(
                            value: t.id,
                            child: Text(
                              t.fullName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setSheetState(() => technicianId = value),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Motivo (opcional)',
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        onPressed: technicianId == null
                            ? null
                            : () => Navigator.of(sheetContext).pop(true),
                        child: const Text(
                          'Confirmar',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (confirmed == true && technicianId != null && context.mounted) {
      final error = await state.assign(
        technicianId: technicianId!,
        reason: reasonController.text.trim().isEmpty
            ? null
            : reasonController.text.trim(),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(appResultSnackBar(error, 'Ticket asignado.'));
    }
  }

  Future<void> _changeStatus(
    BuildContext context,
    TicketDetailState state,
    String status,
  ) async {
    // Devolver un ticket resuelto a "En proceso" es reabrirlo: el técnico necesita saber qué faltó.
    String? reason;
    if (state.ticket?.status == 'Resuelto' && status == 'EnProceso') {
      reason = await showReopenDialog(context);
      if (reason == null || !context.mounted) return;
    }
    final error = await state.changeStatus(status, reason: reason);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(error, 'Estado actualizado.'));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<TicketDetailState>(
      builder: (context, state, _) {
        if (state.loading && state.ticket == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.ticket == null) {
          return PlaceholderScreen.error(state.error!);
        }
        final ticket = state.ticket!;
        final canAssign =
            state.isStaff &&
            ['Abierto', 'SinAsignar', 'Asignado'].contains(ticket.status);
        final transitions = state.isStaff
            ? (StatusLabels.ticketAllowedTransitions[ticket.status] ?? const [])
            : const <String>[];
        return RefreshIndicator(
          onRefresh: state.load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ClaySurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ticket.clientName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        StatusChip(value: ticket.status),
                      ],
                    ),
                    const SizedBox(height: 12),
                    MachineInfoPanel(
                      locationName: ticket.clientLocationName,
                      cityName: ticket.cityName,
                      area: ticket.assetArea,
                      lastMeterReading: ticket.lastMeterReading,
                      showCounter: !ticket.isExternal,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text(
                          'Prioridad: ',
                          style: TextStyle(color: AppColors.inkSecondary),
                        ),
                        StatusChip.priority(ticket.priority),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1, color: AppColors.neutralSoft),
                    const SizedBox(height: 16),
                    Text(
                      'Descripción',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(ticket.description),
                    if (ticket.reopenReason != null) ...[
                      const SizedBox(height: 10),
                      WorkCallout(
                        'Motivo de reapertura:\n${ticket.reopenReason}',
                        highlight: true,
                      ),
                    ],
                    if (canAssign || transitions.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: AppColors.neutralSoft),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (canAssign)
                            OutlinedButton.icon(
                              onPressed: state.assigning
                                  ? null
                                  : () => _openAssignSheet(context, state),
                              icon: const Icon(
                                Icons.engineering_outlined,
                                size: 18,
                              ),
                              label: Text(
                                ticket.technicianId != null
                                    ? 'Reasignar técnico'
                                    : 'Asignar técnico',
                              ),
                            ),
                          for (final s in transitions)
                            OutlinedButton.icon(
                              onPressed: state.changingStatus
                                  ? null
                                  : () => _changeStatus(context, state, s),
                              icon: const Icon(Icons.sync_alt, size: 18),
                              label: Text(
                                'Pasar a ${StatusLabels.ticket[s] ?? s}',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (state.isStaff) ...[
                const SizedBox(height: 16),
                _RequiredPartsCard(
                  ticket: ticket,
                  onSave: (parts) async {
                    final error = await state.saveRequiredParts(parts);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        appResultSnackBar(
                          error,
                          'Piezas obligatorias guardadas.',
                        ),
                      );
                    }
                    return error == null;
                  },
                ),
              ],
              const SizedBox(height: 16),
              ClaySurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Equipo',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    _EquipmentInfo(ticket: ticket),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ClaySurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Seguimiento',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    _InfoRow(
                      label: 'Reportado por',
                      value: ticket.reportedByUserName,
                    ),
                    _InfoRow(
                      label: 'Creado',
                      value: _formatDateTime(ticket.createdAt),
                    ),
                    if (ticket.technicianName != null)
                      _InfoRow(
                        label: 'Técnico asignado',
                        value: ticket.technicianName!,
                      ),
                    if (ticket.resolvedAt != null)
                      _InfoRow(
                        label: 'Resuelto',
                        value: _formatDateTime(ticket.resolvedAt!),
                      ),
                    if (ticket.resolvedAt != null &&
                        ticket.resolutionDurationMinutes != null)
                      _InfoRow(
                        label: 'Tiempo de resolución',
                        value: _formatDuration(
                          ticket.resolutionDurationMinutes!,
                        ),
                      ),
                    if (ticket.closedAt != null)
                      _InfoRow(
                        label: 'Cerrado',
                        value: _formatDateTime(ticket.closedAt!),
                      ),
                  ],
                ),
              ),
              if (ticket.resolutionNotes != null) ...[
                const SizedBox(height: 16),
                ClaySurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Descripción de la resolución',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(ticket.resolutionNotes!),
                    ],
                  ),
                ),
              ],
              // Las fotos de evidencia solo las ve el staff (el endpoint no está abierto al rol Cliente).
              if (state.isStaff) ...[
                const SizedBox(height: 16),
                ClaySurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Evidencia fotográfica',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      EvidenceGallery(ticketId: ticket.id),
                      const Divider(height: 28, color: AppColors.neutralSoft),
                      Text(
                        'Piezas descargadas del inventario',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      if (ticket.consumedParts.isEmpty)
                        const Text(
                          'No se ha descargado ninguna pieza en este ticket.',
                          style: TextStyle(color: AppColors.inkSecondary),
                        )
                      else
                        for (final part in ticket.consumedParts)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.inventory_2_outlined,
                              color: AppColors.signalBlue,
                            ),
                            title: Text(part.itemName),
                            subtitle: Text(
                              [
                                'De ${part.sourceName}',
                                if (part.registeredByName != null)
                                  part.registeredByName!,
                                _formatDateTime(part.occurredAt),
                                if (part.deliveredToUser == true)
                                  'Dejado al usuario',
                              ].join(' · '),
                            ),
                            trailing: Text(
                              part.quantityLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                ClaySurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Historial de asignación',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      if (state.history.isEmpty)
                        const Text(
                          'Sin asignaciones todavía.',
                          style: TextStyle(color: AppColors.inkSecondary),
                        )
                      else
                        for (final h in state.history)
                          _AssignmentHistoryRow(
                            entry: h,
                            formatDateTime: _formatDateTime,
                          ),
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
  const _AssignmentHistoryRow({
    required this.entry,
    required this.formatDateTime,
  });

  final AssignmentHistory entry;
  final String Function(String) formatDateTime;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 5),
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: AppColors.signalBlue,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.technicianName ?? 'Sin técnico',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${entry.assignmentType == 'Manual' ? 'Manual' : 'Automático'} · '
                  '${entry.assignedByUserName ?? 'Sistema (automático)'} · '
                  '${formatDateTime(entry.assignedAt)}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.inkSecondary,
                  ),
                ),
                if (entry.reason != null && entry.reason!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      entry.reason!,
                      style: const TextStyle(fontSize: 12),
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

class _EquipmentInfo extends StatelessWidget {
  const _EquipmentInfo({required this.ticket});

  final ServiceTicket ticket;

  @override
  Widget build(BuildContext context) {
    if (!ticket.isExternal) {
      return Text(
        '${ticket.assetBrandName} ${ticket.assetModel} — Serie: ${ticket.assetSerialNumber}',
      );
    }
    if (ticket.hasExternalAssetInfo) {
      return Text(
        '${ticket.externalAssetBrand ?? ''} ${ticket.externalAssetModel ?? ''}'
        '${ticket.externalAssetCounter != null ? ' — Contador: ${ticket.externalAssetCounter}' : ''}\n'
        '(Equipo no catalogado, capturado por el técnico)',
        style: const TextStyle(color: AppColors.inkSecondary),
      );
    }
    return const Text(
      'Equipo no catalogado — todavía sin datos (el técnico los captura al cerrar la visita).',
      style: TextStyle(
        color: AppColors.inkSecondary,
        fontStyle: FontStyle.italic,
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.inkSecondary),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

/// Piezas obligatorias del ticket (solo personal): el técnico no puede resolverlo sin registrarlas.
class _RequiredPartsCard extends StatefulWidget {
  const _RequiredPartsCard({required this.ticket, required this.onSave});

  final ServiceTicket ticket;
  final Future<bool> Function(List<RequiredPart> parts) onSave;

  @override
  State<_RequiredPartsCard> createState() => _RequiredPartsCardState();
}

class _RequiredPartsCardState extends State<_RequiredPartsCard> {
  late List<RequiredPart> _parts = List.of(widget.ticket.requiredParts);

  Timer? _saveTimer;

  // Cada cambio se guarda solo; se espera un instante para no guardar en cada toque del contador.
  void _onChanged(List<RequiredPart> parts) {
    setState(() => _parts = parts);
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), () async {
      final saved = await widget.onSave(_parts);
      // Si el servidor lo rechazó (p. ej. sin existencias), la lista vuelve a lo que sí quedó guardado.
      if (!saved && mounted) {
        setState(() => _parts = List.of(widget.ticket.requiredParts));
      }
    });
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }

  bool get _isOpen =>
      !['Resuelto', 'Cerrado', 'Cancelado'].contains(widget.ticket.status);

  @override
  Widget build(BuildContext context) {
    return ClaySurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Piezas obligatorias',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          const Text(
            'El técnico no podrá resolver el ticket sin registrar estas piezas. Solo el personal puede quitarlas.',
            style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          RequiredPartsEditor(
            parts: _parts,
            enabled: _isOpen,
            assetId: widget.ticket.assetId,
            clientLocationId: widget.ticket.clientLocationId,
            onChanged: _onChanged,
          ),
        ],
      ),
    );
  }
}
