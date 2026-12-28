import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'clay_icon_badge.dart';
import 'clay_surface.dart';

/// Piezas comunes de las pantallas de Admin y Coordinador: cabecera de un registro, datos con icono, secciones,
/// acciones y vacíos. Así todos los detalles se leen igual y ninguno queda como un bloque de texto.

/// Cabecera de un detalle: franja de color con icono y título; debajo, estados, datos y acciones.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.accent = AppColors.signalBlue,
    this.chips = const [],
    this.body = const [],
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Color de la franja: el del estado principal del registro.
  final Color accent;
  final List<Widget> chips;
  final List<Widget> body;
  final List<HeroAction> actions;

  @override
  Widget build(BuildContext context) {
    // La franja se oscurece para que el texto blanco contraste incluso con ámbar o gris.
    final deep = Color.alphaBlend(
      AppColors.inkPrimary.withValues(alpha: 0.38),
      accent,
    );
    final mid = Color.alphaBlend(
      AppColors.inkPrimary.withValues(alpha: 0.12),
      accent,
    );
    final hasBody = chips.isNotEmpty || body.isNotEmpty || actions.isNotEmpty;
    return ClaySurface(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [deep, mid],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(icon, color: Colors.white, size: 27),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (hasBody)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (chips.isNotEmpty)
                      Wrap(spacing: 8, runSpacing: 8, children: chips),
                    if (chips.isNotEmpty && body.isNotEmpty)
                      const SizedBox(height: 8),
                    ...body,
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      ActionBar(actions: actions),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bloque de un formulario: los campos agrupados bajo un título con icono.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.icon,
    required this.title,
    required this.fields,
  });

  final IconData icon;
  final String title;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: ClaySurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClayIconBadge(icon: icon, color: AppColors.signalBlue),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ...fields,
          ],
        ),
      ),
    );
  }
}

/// Dato con icono: etiqueta pequeña arriba y valor destacado debajo.
class FactRow extends StatelessWidget {
  const FactRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.color = AppColors.signalBlue,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClayIconBadge(icon: icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                  ).merge(AppTextStyles.tabularNumber),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Acción de un registro: botón cuadrado con icono arriba y nombre debajo.
class HeroAction {
  const HeroAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.primary = false,
  });

  final IconData icon;
  final String label;

  /// Null = deshabilitada.
  final VoidCallback? onTap;
  final bool danger;
  final bool primary;
}

/// Acciones en columnas iguales (hasta tres por fila): caben nombres largos en un celular.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.actions});

  final List<HeroAction> actions;

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = actions.length == 4
            ? 2
            : (actions.length < 3 ? actions.length : 3);
        final width =
            (constraints.maxWidth - gap * (perRow - 1)) / perRow - 0.01;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final action in actions)
              SizedBox(
                width: width,
                child: _ActionButton(action: action),
              ),
          ],
        );
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action});

  final HeroAction action;

  @override
  Widget build(BuildContext context) {
    final enabled = action.onTap != null;
    final base = action.danger ? AppColors.signalRed : AppColors.signalBlue;
    final filled = action.primary && enabled;
    final foreground = !enabled
        ? AppColors.neutral
        : (filled ? Colors.white : base);
    return Material(
      color: filled
          ? base
          : (enabled ? base : AppColors.neutral).withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: action.onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(action.icon, size: 21, color: foreground),
                const SizedBox(height: 4),
                Text(
                  action.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Título de sección con icono, cantidad y, si aplica, un botón para agregar.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.count,
    this.actionLabel,
    this.actionIcon = Icons.add,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final int? count;
  final String? actionLabel;
  final IconData actionIcon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.signalBlue),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          if (count != null && count! > 0) ...[
            const SizedBox(width: 8),
            CountPill(count: count!),
          ],
          const Spacer(),
          if (actionLabel != null)
            TextButton.icon(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.signalBlue,
                backgroundColor: AppColors.signalBlue.withValues(alpha: 0.10),
              ),
              icon: Icon(actionIcon, size: 18),
              label: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class CountPill extends StatelessWidget {
  const CountPill({
    super.key,
    required this.count,
    this.color = AppColors.signalBlue,
  });

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      '$count',
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w800,
        fontSize: 12,
      ).merge(AppTextStyles.tabularNumber),
    ),
  );
}

/// Sección o lista sin datos: icono y frase, en vez de una línea gris suelta.
class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: AppColors.claySurface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.neutralSoft, width: 1.5),
      ),
      child: Column(
        children: [
          ClayIconBadge(
            icon: icon,
            color: AppColors.neutral,
            size: 44,
            iconSize: 22,
          ),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.inkSecondary),
          ),
        ],
      ),
    );
  }
}

/// Aviso corto dentro de una tarjeta (una condición, una ayuda o un error).
class NoteBox extends StatelessWidget {
  const NoteBox({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.color = AppColors.signalBlue,
  });

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Indicador: cifra grande y nombre. Se usa en fila sobre las listas y en los detalles.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.color = AppColors.signalBlue,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ).merge(AppTextStyles.tabularNumber),
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.inkSecondary,
              fontSize: 11,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Indicadores en columnas del mismo ancho y alto.
class StatRow extends StatelessWidget {
  const StatRow({super.key, required this.tiles});

  final List<StatTile> tiles;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: tiles[i]),
        ],
      ],
    ),
  );
}
