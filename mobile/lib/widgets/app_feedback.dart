import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

enum AppMessageType { success, error, warning, info }

/// Aviso emergente común: icono y color según lo que pasó, para que se entienda sin tener que leerlo entero.
SnackBar appSnackBar(
  String message, {
  AppMessageType type = AppMessageType.info,
  SnackBarAction? action,
}) {
  final (icon, color) = switch (type) {
    AppMessageType.success => (
      Icons.check_circle_outline,
      const Color(0xFF4ADE80),
    ),
    AppMessageType.error => (Icons.error_outline, const Color(0xFFFF8A8A)),
    AppMessageType.warning => (
      Icons.warning_amber_rounded,
      AppColors.signalAmber,
    ),
    AppMessageType.info => (Icons.info_outline, AppColors.signalBlueBright),
  };
  return SnackBar(
    action: action,
    // Los errores se quedan más tiempo: suelen traer una explicación que hay que leer.
    duration: Duration(
      seconds: type == AppMessageType.error || action != null ? 6 : 4,
    ),
    content: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(message)),
      ],
    ),
  );
}

/// El desenlace de una acción: el motivo si falló ([error]), o [done] si salió bien.
SnackBar appResultSnackBar(String? error, String done) => appSnackBar(
  error ?? done,
  type: error == null ? AppMessageType.success : AppMessageType.error,
);

/// Confirmación antes de desactivar algo: un toque accidental no debe dejar a nadie por fuera.
Future<bool> confirmDeactivation(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.signalRed),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Desactivar'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
