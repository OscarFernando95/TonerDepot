import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/maintenance_order.dart';
import '../models/my_work_filters.dart';
import '../models/status_labels.dart';
import '../widgets/status_chip.dart';
import '../state/my_work_state.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_gradient_border.dart';
import '../widgets/checkin_sheet.dart';
import '../widgets/checkout_sheet.dart';
import '../widgets/clay_surface.dart';
import '../widgets/installation_card.dart';
import '../widgets/maintenance_choice_dialog.dart';
import '../widgets/maintenance_order_thread.dart';
import '../widgets/maintenance_schedule_picker.dart';
import '../widgets/order_card.dart';
import '../widgets/ticket_card.dart';
import '../models/service_ticket.dart';
import '../models/pending_installation.dart';
import '../widgets/app_feedback.dart';
import '../widgets/view_mode_toggle.dart';

/// Contenido de "/my-work" — sin Scaffold/AppBar propios, porque vive como
/// el `child` de AppShell (ver screens/app_shell.dart), que provee AppBar,
/// Drawer y logout comunes a todas las rutas.
class MyWorkScreen extends StatefulWidget {
  const MyWorkScreen({super.key, this.focusId});

  /// Trabajo que se quiere ver (viene del botón "Iniciar" del Inicio): sale de primero y resaltado.
  final String? focusId;

  @override
  State<MyWorkScreen> createState() => _MyWorkScreenState();
}

class _MyWorkScreenState extends State<MyWorkScreen> {
  late final MyWorkState _state;
  String? _actingOnId;

  @override
  void initState() {
    super.initState();
    _state = context.read<MyWorkState>();
  }

  /// Todo check-in pasa por la misma hoja de confirmación; nada se registra por tocar la tarjeta.
  Future<void> _openCheckIn({
    required CheckInSubject subject,
    required bool requiresPhoto,
    required Future<String?> Function(XFile? photo) action,
  }) async {
    final done = await CheckInSheet.show(
      context,
      subject: subject,
      requiresPhoto: requiresPhoto,
      onSubmit: action,
    );
    if (done != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      appSnackBar('Check-in registrado.', type: AppMessageType.success),
    );
  }

  Future<void> _checkInTicket(ServiceTicket t) => _openCheckIn(
    subject: CheckInSubject(
      kind: 'Ticket',
      title: t.assetModel == null
          ? 'Equipo del cliente'
          : '${t.assetBrandName} ${t.assetModel}',
      serialNumber: t.assetSerialNumber,
      clientName: t.clientName,
      locationName: t.clientLocationName,
      cityName: t.cityName,
      area: t.assetArea,
      detail: t.description,
      reopenReason: t.reopenReason,
    ),
    requiresPhoto: !t.isRevisit,
    action: (photo) => _state.checkInTicket(t, photo),
  );

  Future<void> _checkInOrder(MaintenanceOrder o) => _openCheckIn(
    subject: CheckInSubject(
      kind: 'Mantenimiento',
      title: '${o.assetBrandName} ${o.assetModel}',
      serialNumber: o.assetSerialNumber,
      clientName: o.clientName ?? 'Sin cliente',
      locationName: o.clientLocationName,
      cityName: o.cityName,
      area: o.assetArea,
      detail: o.descriptionLines,
    ),
    requiresPhoto: true,
    action: (photo) => _state.checkInOrder(o, photo!),
  );

  Future<void> _checkInInstallation(PendingInstallation i) => _openCheckIn(
    subject: CheckInSubject(
      kind: 'Instalación',
      title: '${i.assetBrandName} ${i.model}',
      serialNumber: i.serialNumber,
      clientName: i.clientName,
      locationName: i.clientLocationName,
      cityName: i.cityName,
      area: i.area,
    ),
    requiresPhoto: false,
    action: (_) => _state.checkInInstallation(i),
  );

  /// Confirma y cancela un mantenimiento que el técnico inició y todavía no empezó.
  Future<void> _handleCancelStarted(MaintenanceOrder order) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cancelar el mantenimiento?'),
        content: Text(
          '${order.assetBrandName} ${order.assetModel} · Serie ${order.assetSerialNumber}\n\n'
          'El equipo queda libre y el cronograma sigue como estaba.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancelar mantenimiento'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await waitForDialogExit();
    if (!mounted) return;
    setState(() => _actingOnId = order.id);
    final error = await _state.cancelStartedMaintenance(order);
    if (!mounted) return;
    setState(() => _actingOnId = null);
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(error, 'Mantenimiento cancelado.'));
  }

  /// Día y hora del mantenimiento: se elige en hora local y se manda como ISO UTC (ver MyWorkState.scheduleOrder).
  Future<void> _handleSchedule(MaintenanceOrder order) async {
    final chosen = await pickMaintenanceSchedule(
      context,
      current: order.plannedAt,
    );
    if (chosen == null || !mounted) return;
    final error = await _state.scheduleOrder(order, chosen);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(error, 'Mantenimiento programado.'));
  }

  /// Con la visita en curso (EnProceso) el hilo queda de solo lectura para el técnico.
  void _handleOpenThread(MaintenanceOrder order) {
    final inProgress = order.status == 'EnProceso';
    MaintenanceOrderThreadSheet.show(
      context,
      orderId: order.id,
      title: '${order.assetBrandName} ${order.assetModel}',
      readOnly: order.isThreadReadOnly || inProgress,
      readOnlyNote: inProgress
          ? 'La visita ya está en curso: el hilo es de solo lectura.'
          : null,
    );
  }

  Future<void> _handleCheckOut(MyWorkState state) async {
    // Se envía con la hoja abierta: si falla (stock, red), el técnico no pierde lo que llenó y reintenta.
    var resolved = true;
    final done = await CheckoutSheet.show(
      context,
      inventoryApi: state.inventoryApi,
      activeTicket: state.activeTicket,
      activeOrder: state.activeOrder,
      activeInstallation: state.activeInstallation,
      onSubmit: (submission) {
        resolved = submission.request.resolved;
        return state.checkOut(
          submission.request,
          photo: submission.photo,
          counterPhoto: submission.counterPhoto,
          signature: submission.signature,
          uploads: submission.uploads,
        );
      },
    );
    if (done != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      appSnackBar(
        resolved
            ? 'Check-out registrado. Trabajo resuelto.'
            : 'Check-out registrado.',
        type: AppMessageType.success,
      ),
    );
    // La visita ya quedó cerrada; los avisos de stock son informativos.
    if (state.lastStockWarnings.isNotEmpty) {
      await _showStockWarnings(state.lastStockWarnings);
    }
  }

  Future<void> _showStockWarnings(List<String> warnings) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Avisos de inventario'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('La visita ya quedó cerrada.'),
              const SizedBox(height: 8),
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $w'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ViewModeBuilder(
      screen: 'my-work',
      builder: (context, compact, toggle) => Consumer<MyWorkState>(
        builder: (context, state, _) {
          if (state.loading && state.tickets.isEmpty && state.orders.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          final focus = widget.focusId;
          final focusedTicket = state.checkInableTickets
              .where((t) => t.id == focus)
              .firstOrNull;
          final focusedOrder = state.checkInableOrders
              .where((o) => o.id == focus)
              .firstOrNull;
          final focusedInstallation = state.pendingInstallations
              .where((i) => i.assetId == focus)
              .firstOrNull;
          // En vista de lista cada trabajo queda plegado; el seleccionado y la visita en curso van completos.
          Widget entry({
            required String id,
            required Widget card,
            required String title,
            required String subtitle,
            required Color accent,
            required Widget trailing,
            bool isActive = false,
          }) {
            if (!compact || id == focus) return card;
            return ExpandableCompactRow(
              key: ValueKey(id),
              accent: accent,
              title: title,
              subtitle: subtitle,
              trailing: trailing,
              initiallyExpanded: isActive,
              card: card,
            );
          }

          Widget ticketEntry(ServiceTicket t, TicketCard card) => entry(
            id: t.id,
            card: card,
            title: t.clientName,
            subtitle: '${t.clientLocationName} · ${t.description}',
            accent: StatusLabels.colorFor(t.status),
            trailing: StatusChip(value: t.status),
            isActive: card.isActive,
          );
          Widget ticketCard(ServiceTicket t) => ticketEntry(
            t,
            TicketCard(
              ticket: t,
              focused: t.id == focus,
              canCheckIn: !state.isBusy,
              isActive: state.activeTicket?.id == t.id,
              checkingIn: _actingOnId == t.id,
              onCheckIn: () => _checkInTicket(t),
            ),
          );
          Widget orderCard(MaintenanceOrder o) => entry(
            id: o.id,
            title: '${o.assetBrandName} ${o.assetModel}',
            subtitle: [
              o.clientName,
              o.clientLocationName,
              'Serie ${o.assetSerialNumber}',
            ].whereType<String>().join(' · '),
            accent: StatusLabels.colorFor(o.status),
            trailing: StatusChip(value: o.status),
            isActive: state.activeOrder?.id == o.id,
            card: OrderCard(
              order: o,
              canCheckIn: !state.isBusy,
              isActive: state.activeOrder?.id == o.id,
              checkingIn: _actingOnId == o.id,
              onCheckIn: () => _checkInOrder(o),
              onCancel: () => _handleCancelStarted(o),
              onSchedule: () => _handleSchedule(o),
              onOpenThread: () => _handleOpenThread(o),
            ),
          );
          Widget installationCard(PendingInstallation i) => entry(
            id: i.assetId,
            title: '${i.assetBrandName} ${i.model}',
            subtitle: '${i.clientName} · ${i.clientLocationName}',
            accent: i.takenByAnotherTechnician
                ? AppColors.signalAmber
                : AppColors.signalBlueBright,
            trailing: Text(
              i.takenByAnotherTechnician ? 'Tomada' : 'Por instalar',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            isActive: state.activeInstallation?.assetId == i.assetId,
            card: InstallationCard(
              installation: i,
              canCheckIn: !state.isBusy,
              isActive: state.activeInstallation?.assetId == i.assetId,
              checkingIn: _actingOnId == i.assetId,
              onCheckIn: () => _checkInInstallation(i),
            ),
          );
          return RefreshIndicator(
            onRefresh: state.loadAll,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (state.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ClaySurface(
                      color: AppColors.signalRedWash,
                      borderColor: AppColors.signalRed,
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        state.error!,
                        style: const TextStyle(color: AppColors.signalRed),
                      ),
                    ),
                  ),
                if (state.isBusy)
                  _ActiveVisitCard(
                    state: state,
                    onCheckOut: () => _handleCheckOut(state),
                  ),
                ViewModeBar(compact: compact, onPressed: toggle),
                if (focusedTicket != null ||
                    focusedOrder != null ||
                    focusedInstallation != null) ...[
                  const _SectionHeader(title: 'Trabajo seleccionado', count: 1),
                  if (focusedTicket != null) ticketCard(focusedTicket),
                  if (focusedOrder != null) orderCard(focusedOrder),
                  if (focusedInstallation != null)
                    installationCard(focusedInstallation),
                ],
                const SizedBox(height: 16),
                _SectionHeader(
                  title: 'Mis tickets',
                  count: state.checkInableTickets.length,
                ),
                if (state.checkInableTickets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'No tienes tickets pendientes.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ...state.checkInableTickets
                    .where((t) => t.id != focus)
                    .map(ticketCard),
                const SizedBox(height: 16),
                _SectionHeader(
                  title: 'Órdenes de mantenimiento',
                  count: state.checkInableOrders.length,
                ),
                if (state.checkInableOrders.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'No tienes órdenes pendientes.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ...state.checkInableOrders
                    .where((o) => o.id != focus)
                    .map(orderCard),
                const SizedBox(height: 16),
                _SectionHeader(
                  title: 'De mis máquinas',
                  count: state.machineTickets.length,
                ),
                if (state.machineTickets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'Tus máquinas no tienen tickets pendientes.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                // Solo lectura: son tickets de otro técnico o sin asignar, sin check-in.
                ...state.machineTickets.map(
                  (t) => ticketEntry(
                    t,
                    TicketCard(
                      ticket: t,
                      canCheckIn: false,
                      isActive: false,
                      checkingIn: false,
                      onCheckIn: () {},
                      assigneeLabel: ticketAssigneeLabel(t),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _SectionHeader(
                  title: 'Instalaciones pendientes',
                  count: state.pendingInstallations.length,
                ),
                if (state.pendingInstallations.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'No hay instalaciones pendientes.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ...state.pendingInstallations
                    .where((i) => i.assetId != focus)
                    .map(installationCard),
                const SizedBox(height: 32),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ActiveVisitCard extends StatelessWidget {
  const _ActiveVisitCard({required this.state, required this.onCheckOut});

  final MyWorkState state;
  final VoidCallback onCheckOut;

  @override
  Widget build(BuildContext context) {
    final ticket = state.activeTicket;
    final order = state.activeOrder;
    final installation = state.activeInstallation;
    return ClaySurface(
      color: AppColors.signalBlueWash,
      borderColor: AppColors.signalBlueBright,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Visita en curso',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: AppColors.signalBlueBright,
            ),
          ),
          const SizedBox(height: 8),
          if (ticket != null)
            Text(
              '${ticket.clientName} — ${ticket.clientLocationName}\n${ticket.description}',
            ),
          if (order != null)
            Text(
              '${order.assetBrandName} ${order.assetModel} — ${order.assetSerialNumber}',
            ),
          if (installation != null)
            Text(
              '${installation.clientName} — ${installation.clientLocationName}\n'
              '${installation.assetBrandName} ${installation.model} — ${installation.serialNumber}',
            ),
          const SizedBox(height: 12),
          AnimatedGradientBorder(
            backgroundColor: AppColors.signalBlueWash,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: state.busyWithAction ? null : onCheckOut,
                icon: const Icon(Icons.logout, size: 18),
                label: const Text('Check-out'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Encabezado de sección con el mismo lenguaje visual de "caja" que el
/// resto de la app (ClaySurface) — antes era un Text suelto sin diseño,
/// ver ClaySurface/ClayCard (widgets/clay_surface.dart).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return ClaySurface(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      child: Center(
        child: Text(
          '$title ($count)',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
