import 'package:flutter/material.dart';

import '../models/service_ticket.dart';
import '../models/status_labels.dart';
import '../theme/app_theme.dart';
import 'clay_icon_badge.dart';
import 'machine_info_panel.dart';
import 'status_chip.dart';
import 'work_card_frame.dart';
import 'animated_gradient_border.dart';

class TicketCard extends StatelessWidget {
  const TicketCard({
    super.key,
    required this.ticket,
    required this.canCheckIn,
    required this.isActive,
    required this.checkingIn,
    required this.onCheckIn,
    this.assigneeLabel,
    this.focused = false,
  });

  /// Se llegó aquí a ver este ticket: se resalta y se muestra completo.
  final bool focused;

  final ServiceTicket ticket;
  final bool canCheckIn;
  final bool isActive;
  final bool checkingIn;
  final VoidCallback onCheckIn;

  /// Si viene, se muestra quién tiene el ticket ('Sin asignar' o el nombre del técnico) — para listas de solo lectura.
  final String? assigneeLabel;

  @override
  Widget build(BuildContext context) {
    final equipment = ticket.isExternal
        ? ticket.clientName
        : '${ticket.assetBrandName ?? ''} ${ticket.assetModel ?? ''}'.trim();
    return WorkCardFrame(
      accent: StatusLabels.priorityColor(ticket.priority),
      highlighted: isActive || focused,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Mismo ícono/color que _TicketListItem en tickets_list_screen.dart
              // (icono del dominio + color por prioridad).
              ClayIconBadge(
                icon: Icons.confirmation_number_outlined,
                color: StatusLabels.priorityColor(ticket.priority),
              ),
              const SizedBox(width: 10),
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
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusChip(value: ticket.priority, isPriority: true),
              StatusChip(value: ticket.status),
            ],
          ),
          const SizedBox(height: 10),
          MachineInfoPanel(
            clientName: ticket.clientName,
            locationName: ticket.clientLocationName,
            cityName: ticket.cityName,
            area: ticket.assetArea,
            lastMeterReading: ticket.lastMeterReading,
            showCounter: !ticket.isExternal,
            compact: true,
          ),
          const SizedBox(height: 10),
          if (ticket.pendingReopenReason != null) ...[
            WorkCallout(
              'Reabierto. Falta:\n${ticket.pendingReopenReason}',
              highlight: true,
            ),
            const SizedBox(height: 8),
          ],
          WorkCallout(ticket.description, expanded: focused),
          if (ticket.requiredParts.isNotEmpty) ...[
            const SizedBox(height: 8),
            WorkCallout(
              'Piezas obligatorias:\n${ticket.requiredPartsBullets}',
              highlight: true,
            ),
          ],
          if (ticket.isExternal) ...[
            const SizedBox(height: 8),
            const Text(
              'Equipo no catalogado (cliente externo)',
              style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
            ),
          ],
          if (assigneeLabel != null) ...[
            const SizedBox(height: 8),
            WorkChip(
              icon: Icons.person_outline,
              label: 'Asignado a: $assigneeLabel',
            ),
          ],
          if (canCheckIn && !isActive) ...[
            const SizedBox(height: 12),
            AnimatedGradientBorder(
              backgroundColor: isActive
                  ? AppColors.claySurfaceRaised
                  : AppColors.claySurface,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: checkingIn ? null : onCheckIn,
                  icon: checkingIn
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login, size: 18),
                  label: const Text('Check-in'),
                ),
              ),
            ),
          ],
          if (isActive) ...[
            const SizedBox(height: 8),
            const Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Visita en curso',
                style: TextStyle(
                  color: AppColors.signalBlueBright,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
