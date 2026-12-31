import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'clay_icon_badge.dart';
import 'clay_surface.dart';
import 'machine_bits.dart';

/// Tarjeta de un registro (activo, cliente, contrato, orden, cronograma), con la misma forma que en la web:
/// icono, título y estado arriba; datos con icono; y al pie una franja con el dato que más se consulta.
class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    this.subtitle,
    this.status,
    this.lines = const [],
    this.description,
    this.metricLabel,
    this.metricValue,
    this.metricIcon = Icons.speed_outlined,
    this.footer,
    this.onTap,
    this.showChevron = false,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String? subtitle;
  final Widget? status;
  final List<(IconData, String)> lines;

  /// Se recorta a tres líneas con puntos suspensivos; completa se lee en el detalle.
  final String? description;
  final String? metricLabel;
  final String? metricValue;
  final IconData metricIcon;
  final Widget? footer;
  final VoidCallback? onTap;

  /// Flecha a la derecha del título: indica que al tocar la tarjeta hay más detalle.
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    return ClayCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClayIconBadge(icon: icon, color: accent, size: 42, iconSize: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: AppColors.inkSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              if (showChevron)
                const Icon(Icons.chevron_right, color: AppColors.inkSecondary),
            ],
          ),
          // El estado va en su renglón: en el ancho de un celular, al lado del título lo parte en tres.
          if (status != null) ...[const SizedBox(height: 10), status!],
          if (lines.isNotEmpty) const SizedBox(height: 4),
          for (final (lineIcon, text) in lines)
            MachineInfoLine(icon: lineIcon, text: text),
          if (description != null) ...[
            const SizedBox(height: 10),
            _Panel(
              child: Text(
                description!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
          ],
          if (metricLabel != null) ...[
            const SizedBox(height: 10),
            _Panel(
              child: Row(
                children: [
                  Icon(metricIcon, size: 16, color: AppColors.inkSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      metricLabel!,
                      style: const TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Text(
                    metricValue ?? '—',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ).merge(AppTextStyles.tabularNumber),
                  ),
                ],
              ),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 10), footer!],
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.inkSecondary.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

/// Contador con separador de miles para la franja de la tarjeta.
String counterLabel(num? value) => value == null
    ? 'Sin lecturas'
    : value.round().toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => '.',
      );
