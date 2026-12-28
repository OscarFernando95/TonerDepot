import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Reserva la franja inferior del sistema para toda la app. SafeArea la descuenta del MediaQuery, así que las
/// pantallas que ya la sumaban no la cuentan dos veces.
class SystemNavigationInset extends StatelessWidget {
  const SystemNavigationInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        systemNavigationBarColor: AppColors.claySurface,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: ColoredBox(
        color: AppColors.claySurface,
        child: SafeArea(top: false, left: false, right: false, child: child),
      ),
    );
  }
}
