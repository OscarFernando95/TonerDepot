import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/clay_surface.dart';

/// Estado vacío o de error de una pantalla: icono en insignia + título + explicación, en vez de un texto suelto.
/// Sin [message] es el aviso de "todavía no disponible en la app".
class PlaceholderScreen extends StatelessWidget {
  const PlaceholderScreen({
    super.key,
    required this.title,
    this.message = _unavailable,
    this.icon,
  }) : isError = false;

  /// No se pudo cargar: se muestra el motivo que dio el servidor.
  const PlaceholderScreen.error(this.message, {super.key})
    : title = 'No se pudo cargar',
      icon = Icons.cloud_off_outlined,
      isError = true;

  static const _unavailable =
      'Esta función todavía no está disponible en la app móvil.';

  final String title;
  final String message;
  final IconData? icon;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final pending = message == _unavailable;
    final color = isError
        ? AppColors.signalRed
        : (pending ? AppColors.signalAmber : AppColors.signalBlue);
    final wash = isError
        ? AppColors.signalRedWash
        : (pending ? AppColors.signalAmberWash : AppColors.signalBlueWash);
    // Si el espacio no alcanza (pantallas bajas, teclado o muchos filtros encima) se desplaza en vez de desbordar.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0,
          ),
          child: Center(child: _card(context, pending, color, wash)),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, bool pending, Color color, Color wash) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: ClaySurface(
          radius: 24,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(shape: BoxShape.circle, color: wash),
                child: Icon(
                  icon ??
                      (pending
                          ? Icons.hourglass_top_outlined
                          : Icons.inbox_outlined),
                  size: 30,
                  color: color,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: const TextStyle(color: AppColors.inkSecondary),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
