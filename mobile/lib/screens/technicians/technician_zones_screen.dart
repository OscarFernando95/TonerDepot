import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';
import '../../widgets/record_card.dart';

import 'package:provider/provider.dart';

import '../../models/technician_asset.dart';
import '../../models/zone.dart';
import '../../services/api_client.dart';
import '../../state/technician_zones_state.dart';
import '../../state/technician_linked_assets_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/list_search_field.dart';
import '../common/placeholder_screen.dart';
import 'link_assets_screen.dart';

/// Detalle de gestión de un técnico — zonas (de las que se deriva su cobertura de municipios) y activos
/// vinculados (ver TechnicianLinkedAssetsState: gobierna qué ve el técnico
/// en "Lectura de contadores"). `extra` del push (ver router/app_router.dart)
/// trae el nombre para no tener que volver a listar técnicos solo para el
/// título del AppBar.
class TechnicianZonesScreen extends StatelessWidget {
  const TechnicianZonesScreen({
    super.key,
    required this.technicianId,
    this.technicianName,
  });

  final String technicianId;
  final String? technicianName;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) =>
              TechnicianZonesState(ApiClient.instance, technicianId)..load(),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              TechnicianLinkedAssetsState(ApiClient.instance, technicianId)
                ..load(),
        ),
      ],
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: ScreenTitle(
              icon: Icons.map_outlined,
              title: 'Zonas y activos',
              subtitle: technicianName,
            ),
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Zonas'),
                Tab(text: 'Activos vinculados'),
              ],
            ),
          ),
          body: const TabBarView(children: [_ZonesBody(), _LinkedAssetsBody()]),
        ),
      ),
    );
  }
}

class _ZonesBody extends StatelessWidget {
  const _ZonesBody();

  void _showError(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(appSnackBar(message, type: AppMessageType.error));
  }

  /// Elige una zona (selección única) entre las `candidates`. null = cancelado.
  Future<String?> _pickZone(
    BuildContext context,
    List<Zone> candidates,
    String title,
  ) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.claySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (sheetContext, scrollController) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(sheetContext).padding.bottom + 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(sheetContext).textTheme.titleMedium),
              const SizedBox(height: 12),
              Expanded(
                child: candidates.isEmpty
                    ? const Center(
                        child: Text(
                          'No hay más zonas disponibles.',
                          style: TextStyle(color: AppColors.inkSecondary),
                        ),
                      )
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: candidates.length,
                        itemBuilder: (context, index) {
                          final zone = candidates[index];
                          return ClayCard(
                            onTap: () =>
                                Navigator.of(sheetContext).pop(zone.id),
                            child: Row(
                              children: [
                                const ClayIconBadge(
                                  icon: Icons.map_outlined,
                                  color: AppColors.signalBlue,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        zone.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        zone.cities.isEmpty
                                            ? 'Sin municipios'
                                            : zone.cities
                                                  .map((c) => c.name)
                                                  .join(', '),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.inkSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _assign(
    BuildContext context,
    TechnicianZonesState state, {
    String? replacing,
  }) async {
    final zoneId = await _pickZone(
      context,
      state.availableZones,
      replacing == null ? 'Elegir zona' : 'Cambiar de zona',
    );
    if (zoneId == null || !context.mounted) return;
    final error = replacing == null
        ? await state.addZone(zoneId)
        : await state.replaceZone(replacing, zoneId);
    if (error != null && context.mounted) _showError(context, error);
  }

  Future<void> _remove(
    BuildContext context,
    TechnicianZonesState state,
    TechnicianZone zone,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Quitar zona'),
        content: Text(
          '¿Quitar la zona "${zone.zoneName}" de este técnico? Dejará de cubrir sus municipios.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final error = await state.removeZone(zone.zoneId);
    if (error != null && context.mounted) _showError(context, error);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<TechnicianZonesState>(
      builder: (context, state, _) {
        if (state.loading && state.allZones.isEmpty && state.zones.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null &&
            state.allZones.isEmpty &&
            state.zones.isEmpty) {
          return PlaceholderScreen.error(state.error!);
        }
        final canAssign =
            !state.busyWithAction && state.availableZones.isNotEmpty;
        final single = state.zones.length == 1;
        final cityCount = {for (final z in state.zones) ...z.cityNames}.length;
        return RefreshIndicator(
          onRefresh: state.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              HeroCard(
                icon: Icons.map_outlined,
                title: state.zones.isEmpty
                    ? 'Sin zona asignada'
                    : (cityCount == 1
                          ? 'Cubre 1 municipio'
                          : 'Cubre $cityCount municipios'),
                subtitle: 'La cobertura sale de las zonas asignadas.',
                accent: state.zones.isEmpty
                    ? AppColors.signalAmber
                    : AppColors.signalBlue,
                actions: [
                  HeroAction(
                    icon: single
                        ? Icons.swap_horiz
                        : Icons.add_location_alt_outlined,
                    label: single ? 'Cambiar zona' : 'Asignar zona',
                    primary: true,
                    onTap: canAssign
                        ? () => _assign(
                            context,
                            state,
                            replacing: single ? state.zones.first.zoneId : null,
                          )
                        : null,
                  ),
                  if (state.zones.isNotEmpty)
                    HeroAction(
                      icon: Icons.add,
                      label: 'Agregar otra zona',
                      onTap: canAssign ? () => _assign(context, state) : null,
                    ),
                ],
              ),
              if (state.allZones.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: NoteBox(
                    text: 'Todavía no hay zonas creadas. Créalas en "Zonas" del menú.',
                  ),
                ),
              SectionHeader(
                icon: Icons.place_outlined,
                title: 'Zonas asignadas',
                count: state.zones.length,
              ),
              if (state.zones.isEmpty)
                const EmptyHint(
                  icon: Icons.map_outlined,
                  text:
                      'Sin zona asignada todavía.\nNo cubre ningún municipio.',
                ),
              for (final item in state.zones)
                ClayCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const ClayIconBadge(
                            icon: Icons.map_outlined,
                            color: AppColors.signalBlue,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              item.zoneName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15.5,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline,
                              color: AppColors.signalRed,
                            ),
                            tooltip: 'Quitar zona',
                            onPressed: state.busyWithAction
                                ? null
                                : () => _remove(context, state, item),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (item.cityNames.isEmpty)
                        const Text(
                          'Sin municipios en esta zona',
                          style: TextStyle(color: AppColors.inkSecondary),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final city in item.cityNames) _Tag(city),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.signalBlue.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );
}

class _LinkedAssetsBody extends StatefulWidget {
  const _LinkedAssetsBody();

  @override
  State<_LinkedAssetsBody> createState() => _LinkedAssetsBodyState();
}

class _LinkedAssetsBodyState extends State<_LinkedAssetsBody> {
  String _query = '';

  void _openPicker(TechnicianLinkedAssetsState state) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider.value(
          value: state,
          child: const LinkAssetsScreen(),
        ),
      ),
    );
  }

  Future<void> _unlink(
    TechnicianLinkedAssetsState state,
    TechnicianAsset item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Desvincular activo'),
        content: Text(
          '¿Quitar ${item.assetBrandName} ${item.model} (serie ${item.serialNumber}) de este técnico?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Desvincular'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await state.unlinkAsset(item.id);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(appResultSnackBar(error, 'Activo desvinculado.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<TechnicianLinkedAssetsState>(
      builder: (context, state, _) {
        if (state.loading && state.linked.isEmpty) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.error != null && state.linked.isEmpty) {
          return Column(
            children: [
              Expanded(child: PlaceholderScreen.error(state.error!)),
              TextButton.icon(
                onPressed: state.load,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          );
        }
        final words = ZoneCityPicking.normalize(_query);
        final shown = state.linked
            .where(
              (l) => ZoneCityPicking.normalize(
                [
                  l.assetBrandName,
                  l.model,
                  l.serialNumber,
                  l.clientName,
                  l.clientLocationName,
                  l.cityName,
                  l.area,
                ].nonNulls.join(' '),
              ).contains(words),
            )
            .toList();
        return RefreshIndicator(
          onRefresh: state.load,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            itemCount: shown.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  key: const ValueKey('header'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      onPressed: state.busyWithAction
                          ? null
                          : () => _openPicker(state),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.link, size: 18),
                      label: const Text('Vincular activos'),
                    ),
                    if (state.linked.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ListSearchField(
                        hint: 'Buscar en los vinculados',
                        initialValue: _query,
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ],
                    SectionHeader(
                      icon: Icons.print_outlined,
                      title: 'Vinculados',
                      count: shown.length,
                    ),
                    if (state.linked.isEmpty)
                      const EmptyHint(
                        icon: Icons.print_disabled_outlined,
                        text: 'Este técnico no tiene activos vinculados todavía.\nNo verá equipos en "Lectura de contadores".',
                      )
                    else if (shown.isEmpty)
                      const EmptyHint(
                        icon: Icons.search_off,
                        text: 'Ningún activo coincide con la búsqueda.',
                      ),
                  ],
                );
              }
              final item = shown[index - 1];
              final byZone = item.source == 'Zone';
              return RecordCard(
                key: ValueKey(item.id),
                icon: Icons.print_outlined,
                accent: AppColors.signalBlue,
                title: '${item.assetBrandName} ${item.model}',
                subtitle: 'Serie ${item.serialNumber}',
                lines: [
                  (Icons.business_outlined, item.clientName ?? 'Sin cliente'),
                  if (item.clientLocationName != null)
                    (Icons.apartment_outlined, item.clientLocationName!),
                  if (item.area != null && item.area!.isNotEmpty)
                    (Icons.meeting_room_outlined, item.area!),
                  if (item.cityName != null)
                    (Icons.place_outlined, item.cityName!),
                ],
                footer: byZone
                    ? const NoteBox(
                        icon: Icons.map_outlined,
                        text: 'Vinculado por su zona: para quitarlo, cambia la zona.',
                      )
                    : ActionBar(
                        actions: [
                          HeroAction(
                            icon: Icons.link_off,
                            label: 'Desvincular',
                            danger: true,
                            onTap: state.busyWithAction
                                ? null
                                : () => _unlink(state, item),
                          ),
                        ],
                      ),
              );
            },
          ),
        );
      },
    );
  }
}
