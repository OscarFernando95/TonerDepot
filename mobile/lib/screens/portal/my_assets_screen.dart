import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/asset.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../state/my_assets_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/status_chip.dart';
import '../common/placeholder_screen.dart';
import '../../widgets/record_card.dart';
import '../../widgets/view_mode_toggle.dart';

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
          return PlaceholderScreen.error(state.error!);
        }
        if (state.isEmpty) {
          return const PlaceholderScreen(
            title: 'Sin activos',
            message: 'Todavía no tienes equipos instalados.',
          );
        }
        final pending = state.pendingInstallations;
        final installed = state.assets;
        return ViewModeBuilder(
          screen: 'my-assets',
          builder: (context, compact, toggle) => RefreshIndicator(
            onRefresh: state.load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ViewModeBar(compact: compact, onPressed: toggle),
                // Sin pendientes no se muestra la sección.
                if (pending.isNotEmpty) ...[
                  const _SectionTitle('Instalaciones pendientes'),
                  for (final asset in pending)
                    _entry(asset, compact, pending: true),
                  const SizedBox(height: 8),
                ],
                if (installed.isNotEmpty) ...[
                  if (pending.isNotEmpty)
                    const _SectionTitle('Equipos instalados'),
                  for (final asset in installed) _entry(asset, compact),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _entry(Asset asset, bool compact, {bool pending = false}) {
    final card = _AssetCard(asset: asset, pending: pending);
    if (!compact) return card;
    return ExpandableCompactRow(
      key: ValueKey(asset.id),
      accent: pending
          ? AppColors.signalAmber
          : StatusLabels.assetLifecycleColor(asset.lifecycleStatus),
      title: '${asset.assetBrandName} ${asset.model}',
      subtitle: [
        'Serie ${asset.serialNumber}',
        asset.currentClientLocationName,
        if (asset.area != null && asset.area!.isNotEmpty) 'Área ${asset.area}',
      ].whereType<String>().join(' · '),
      trailing: StatusChip.assetLifecycle(asset.lifecycleStatus),
      card: card,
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
    return RecordCard(
      icon: pending ? Icons.schedule_outlined : Icons.print_outlined,
      accent: color,
      title: '${asset.assetBrandName} ${asset.model}',
      subtitle: 'Serie ${asset.serialNumber} · ${_assetTypeLabel(asset.type)}',
      status: StatusChip.assetLifecycle(asset.lifecycleStatus),
      lines: [
        if (place.isNotEmpty) (Icons.business_outlined, place),
        if (asset.area != null && asset.area!.isNotEmpty)
          (Icons.meeting_room_outlined, 'Área ${asset.area}'),
      ],
      metricLabel: pending ? null : 'Último contador',
      metricValue: counterLabel(asset.lastMeterReading),
      footer: pending
          ? const Text(
              'Un técnico instalará este equipo próximamente.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            )
          : null,
    );
  }
}

/// Tipo de equipo como lo muestra la web (AssetsView): Impresora | ComputoEquipo.
String _assetTypeLabel(String type) => switch (type) {
  'Impresora' => 'Impresora',
  'ComputoEquipo' => 'Equipo de cómputo',
  _ => type,
};
