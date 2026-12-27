import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'clay_surface.dart';

/// Marco común de las tarjetas de trabajo (ticket, mantenimiento, instalación): una franja de color a la izquierda que
/// dice la urgencia y el contenido a su derecha. [highlighted] marca la visita que está en curso.
class WorkCardFrame extends StatelessWidget {
  const WorkCardFrame({
    super.key,
    required this.accent,
    required this.child,
    this.highlighted = false,
    this.onTap,
  });

  final Color accent;
  final Widget child;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ClayCard(
      onTap: onTap,
      color: highlighted ? AppColors.claySurfaceRaised : null,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: accent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Texto largo (descripción del problema o del mantenimiento) en un recuadro suave, para separarlo de los datos.
class WorkCallout extends StatelessWidget {
  const WorkCallout(
    this.text, {
    super.key,
    this.highlight = false,
    this.expanded = false,
  });
  final String text;

  /// Aviso importante (p. ej. piezas obligatorias): fondo ámbar y sin recorte.
  final bool highlight;

  /// Texto completo, sin recortar.
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight
            ? Colors.amber.withValues(alpha: 0.18)
            : AppColors.inkSecondary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        maxLines: highlight || expanded ? null : 4,
        overflow: highlight || expanded
            ? TextOverflow.visible
            : TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          height: 1.35,
          fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }
}

/// Dato corto con icono (fecha de visita, quién atiende…), en una pastilla.
class WorkChip extends StatelessWidget {
  const WorkChip({
    super.key,
    required this.icon,
    required this.label,
    this.color = AppColors.inkSecondary,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
