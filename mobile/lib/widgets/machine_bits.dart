import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Contador de la máquina en una pastilla, con separador de miles. Se usa en "Mis máquinas" del técnico y en
/// "Mis activos" del cliente.
class MachineCounterPill extends StatelessWidget {
  const MachineCounterPill({super.key, required this.value});
  final double? value;

  static String _thousands(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (m) => '.',
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.signalBlue.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value == null ? '—' : _thousands(value!.round()),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: AppColors.signalBlue,
            ).merge(AppTextStyles.tabularNumber),
          ),
          const Text(
            'contador',
            style: TextStyle(fontSize: 10, color: AppColors.inkSecondary),
          ),
        ],
      ),
    );
  }
}

/// Línea de datos con icono (sede, área, ciudad…).
class MachineInfoLine extends StatelessWidget {
  const MachineInfoLine({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.inkSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.inkSecondary,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
