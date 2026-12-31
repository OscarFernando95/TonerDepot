import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:provider/provider.dart';

import '../../models/asset_model.dart';
import '../../models/rental_retirement.dart';
import '../../services/api_client.dart';
import '../../state/asset_brand_detail_state.dart';
import '../../state/base_kit_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/base_kit_brand_card.dart';
import '../../widgets/base_kit_model_sheet.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/model_form_sheet.dart';
import '../common/placeholder_screen.dart';

class AssetBrandDetailScreen extends StatelessWidget {
  const AssetBrandDetailScreen({
    super.key,
    required this.brandId,
    this.brandName,
  });

  final String brandId;
  final String? brandName;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) =>
              AssetBrandDetailState(ApiClient.instance, brandId)..load(),
        ),
        // Kit base de consumibles de la marca (solo Staff, igual que esta pantalla).
        ChangeNotifierProvider(
          create: (_) => BaseKitState(ApiClient.instance, brandId)..load(),
        ),
      ],
      child: Scaffold(
        // Insignia de cabecera en el AppBar — este detalle no tiene una
        // ClaySurface de encabezado propia (el cuerpo es directamente la
        // lista de modelos), mismo ícono que asset_brands_list_screen.dart.
        appBar: AppBar(
          title: ScreenTitle(
            icon: Icons.category_outlined,
            title: brandName ?? 'Marca',
            subtitle: 'Modelos y kits',
          ),
        ),
        body: const _BrandDetailBody(),
      ),
    );
  }
}

class _BrandDetailBody extends StatelessWidget {
  const _BrandDetailBody();

  Future<void> _showModelSheet(
    BuildContext context,
    AssetBrandDetailState state, {
    AssetModel? existing,
  }) async {
    final saved = await ModelFormSheet.show(
      context,
      existing: existing,
      onSave: (data) => existing == null
          ? state.addModel(
              name: data.name,
              generalPrintThreshold: data.generalPrintThreshold,
              generalMonthsInterval: data.generalMonthsInterval,
              unitsPrintThreshold: data.unitsPrintThreshold,
              unitsMonthsInterval: data.unitsMonthsInterval,
              consumablesPrintThreshold: data.consumablesPrintThreshold,
              rentalRetirementPrintThreshold:
                  data.rentalRetirementPrintThreshold,
              rentalRetirementWarningPrints: data.rentalRetirementWarningPrints,
            )
          : state.updateModel(
              existing.id,
              name: data.name,
              generalPrintThreshold: data.generalPrintThreshold,
              generalMonthsInterval: data.generalMonthsInterval,
              unitsPrintThreshold: data.unitsPrintThreshold,
              unitsMonthsInterval: data.unitsMonthsInterval,
              consumablesPrintThreshold: data.consumablesPrintThreshold,
              rentalRetirementPrintThreshold:
                  data.rentalRetirementPrintThreshold,
              rentalRetirementWarningPrints: data.rentalRetirementWarningPrints,
            ),
    );
    if (saved && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(appResultSnackBar(null, 'Modelo guardado.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AssetBrandDetailState>(
      builder: (context, state, _) {
        if (state.loading && state.models.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.models.isEmpty) {
          return PlaceholderScreen.error(state.error!);
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
              onPressed: state.busyWithAction
                  ? null
                  : () => _showModelSheet(context, state),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Agregar modelo'),
            ),
            const SizedBox(height: 16),
            if (state.models.isEmpty)
              const EmptyHint(
                icon: Icons.print_disabled_outlined,
                text: 'Sin modelos registrados.',
              )
            else
              for (final model in state.models)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClayCard(
                    onTap: state.busyWithAction
                        ? null
                        : () =>
                              _showModelSheet(context, state, existing: model),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                model.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => BaseKitModelSheet.show(
                                context,
                                brandId: state.brandId,
                                modelId: model.id,
                                modelName: model.name,
                              ),
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                size: 16,
                              ),
                              label: const Text('Kit'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        FactRow(
                          icon: Icons.build_outlined,
                          label: 'Mantenimiento general',
                          value:
                              '${model.generalPrintThreshold} impr. / ${model.generalMonthsInterval} meses',
                        ),
                        FactRow(
                          icon: Icons.settings_outlined,
                          label: 'Unidades',
                          value:
                              '${model.unitsPrintThreshold} impr. / ${model.unitsMonthsInterval} meses',
                        ),
                        FactRow(
                          icon: Icons.water_drop_outlined,
                          label: 'Insumos',
                          value: '${model.consumablesPrintThreshold} impr.',
                        ),
                        const SizedBox(height: 4),
                        NoteBox(
                          icon: Icons.event_busy_outlined,
                          color: AppColors.neutral,
                          text: rentalThresholdSummary(
                            model.rentalRetirementPrintThreshold,
                            model.rentalRetirementWarningPrints,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 8),
            const BaseKitBrandCard(),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}
