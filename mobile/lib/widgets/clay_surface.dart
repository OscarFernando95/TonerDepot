import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Superficie "clay": opaca, sombra dual (highlight claro + sombra oscura),
/// alto contraste — para todo contenido crítico (cards de datos, paneles de
/// estado). Nunca glass: el contenido que el técnico necesita leer con sol
/// directo no puede depender de translucidez.
class ClaySurface extends StatelessWidget {
  const ClaySurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  /// Acento de color para banners de estado (error, visita en curso) — la
  /// sombra dual ya distingue la superficie del fondo, esto es solo la señal
  /// de color adicional (nunca la única, ver "Never-Color-Alone" en
  /// widgets/status_chip.dart).
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? AppColors.claySurface,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!, width: 1.5),
        // Elevación "Clay elevado": sombra dual más profunda que el clay
        // original (blur/spread mayores, offset más grande) — la tarjeta
        // se lee como si flotara sobre el fondo en vez de estar pegada.
        boxShadow: [
          BoxShadow(
            color: AppColors.inkPrimary.withValues(alpha: 0.14),
            offset: const Offset(0, 10),
            blurRadius: 26,
            spreadRadius: -10,
          ),
          BoxShadow(
            color: AppColors.inkPrimary.withValues(alpha: 0.06),
            offset: const Offset(0, 1),
            blurRadius: 3,
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.9),
            offset: const Offset(-6, -6),
            blurRadius: 18,
            spreadRadius: -8,
          ),
        ],
      ),
      // Material transparente: sin él, un ListTile dentro de la superficie pinta su fondo y splash debajo del color
      // de la tarjeta y Flutter lanza "ListTile background color or ink splashes may be invisible".
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// ClaySurface con feedback de tap (escala al presionar) — reemplazo directo
/// de `Card(child: ...)` en listas. No usa InkWell/Material: el ripple no
/// calza en una superficie sin borde duro que lo contenga.
class ClayCard extends StatefulWidget {
  const ClayCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.color,
    this.borderColor,
    this.margin = const EdgeInsets.symmetric(vertical: 6),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final EdgeInsetsGeometry margin;

  @override
  State<ClayCard> createState() => _ClayCardState();
}

class _ClayCardState extends State<ClayCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final surface = ClaySurface(
      padding: widget.padding,
      radius: widget.radius,
      color: widget.color,
      borderColor: widget.borderColor,
      child: widget.child,
    );
    final content = AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: const Duration(milliseconds: 100),
      child: surface,
    );
    final wrapped = Padding(padding: widget.margin, child: content);
    if (widget.onTap == null) return wrapped;
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: wrapped,
    );
  }
}
