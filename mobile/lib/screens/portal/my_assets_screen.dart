import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/asset.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../state/my_assets_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/machine_bits.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';

/// Portal Cliente — espejo de solo lectura de MyAssetsView.vue. `MyAssetsState`
/// se instancia local a esta pantalla (no vive en el árbol global de
/// providers de main.dart) porque solo la usa esta ruta.
class MyAssetsScreen extends StatelessWidget {
  const MyAssetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MyAssetsState(ApiClient.instance)..load(),
      child: const _MyAssetsBody(),
    );
  }
}

class _MyAssetsBody extends StatelessWidget {
  const _MyAssetsBody();

  @override
  Widget build(BuildContext context) {
    return Consumer<MyAssetsState>(
      builder: (context, state, _) {
        if (state.loading && state.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                state.error!,
                style: const TextStyle(color: AppColors.signalRed),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        if (state.isEmpty) {
          return const PlaceholderScreen(
            title: 'Sin activos',
            message: 'Todavía no tienes equipos instalados.',
          );
        }
        final pending = state.pendingInstallations;
        final installed = state.assets;
        return RefreshIndicator(
          onRefresh: state.load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Sin pendientes no se muestra la sección.
              if (pending.isNotEmpty) ...[
                const _SectionTitle('Instalaciones pendientes'),
                for (final asset in pending)
                  _AssetCard(asset: asset, pending: true),
                const SizedBox(height: 8),
              ],
              if (installed.isNotEmpty) ...[
                if (pending.isNotEmpty)
                  const _SectionTitle('Equipos instalados'),
                for (final asset in installed) _AssetCard(asset: asset),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 13,
          color: AppColors.inkSecondary,
        ),
      ),
    );
  }
}

/// Un equipo del cliente: qué es, dónde está y cuánto marca. Si todavía no lo instalan, lo dice y no muestra contador.
class _AssetCard extends StatelessWidget {
  const _AssetCard({required this.asset, this.pending = false});

  final Asset asset;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final color = pending
        ? AppColors.signalAmber
        : StatusLabels.assetLifecycleColor(asset.lifecycleStatus);
    final place = [
      asset.currentClientLocationName,
      asset.cityName,
    ].where((e) => e != null && e.isNotEmpty).join(' — ');
    return ClayCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: pending ? Icons.schedule_outlined : Icons.print_outlined,
                color: color,
                size: 42,
                iconSize: 21,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${asset.assetBrandName} ${asset.model}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Serie ${asset.serialNumber} · ${_assetTypeLabel(asset.type)}',
                      style: const TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 12,
                      ).merge(AppTextStyles.tabularNumber),
                    ),
                  ],
                ),
              ),
              if (!pending)
                MachineCounterPill(value: asset.lastMeterReading?.toDouble()),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: StatusChip.assetLifecycle(asset.lifecycleStatus),
          ),
          if (place.isNotEmpty)
            MachineInfoLine(icon: Icons.business_outlined, text: place),
          if (asset.area != null && asset.area!.isNotEmpty)
            MachineInfoLine(
              icon: Icons.meeting_room_outlined,
              text: 'Área ${asset.area}',
            ),
          if (pending) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.signalAmber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Un técnico instalará este equipo próximamente.',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Tipo de equipo como lo muestra la web (AssetsView): Impresora | ComputoEquipo.
String _assetTypeLabel(String type) => switch (type) {
  'Impresora' => 'Impresora',
  'ComputoEquipo' => 'Equipo de cómputo',
  _ => type,
};
