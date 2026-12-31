import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import 'package:go_router/go_router.dart';

import '../../models/technician_visit.dart';
import '../../services/api_client.dart';
import '../../services/realtime_service.dart';
import '../../services/technician_management_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/duration_label.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/status_chip.dart';

/// Visitas de un técnico para auditoría: a quién visitó, qué equipo atendió, cuánto duró, dónde marcó y quién firmó.
/// Solo se registra y se alerta: el check-in nunca se bloquea por estar lejos.
class TechnicianVisitsScreen extends StatefulWidget {
  const TechnicianVisitsScreen({
    super.key,
    required this.technicianId,
    this.technicianName,
  });

  final String technicianId;
  final String? technicianName;

  @override
  State<TechnicianVisitsScreen> createState() => _TechnicianVisitsScreenState();
}

class _TechnicianVisitsScreenState extends State<TechnicianVisitsScreen> {
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<TechnicianVisit> _visits = [];
  String? _nextCursor;
  late final VoidCallback _unsubscribe;

  TechnicianManagementApi get _api =>
      TechnicianManagementApi(ApiClient.instance);

  @override
  void initState() {
    super.initState();
    _load();
    // Check-in/out del técnico desde otro dispositivo: recarga silenciosa (sin spinner).
    _unsubscribe = RealtimeService.instance.subscribe([
      'Visit',
    ], (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = _visits.isEmpty;
        _error = null;
      });
    }
    try {
      final page = await _api.listVisits(widget.technicianId);
      if (!mounted) return;
      setState(() {
        // En una recarga silenciosa no se pierden las páginas anteriores que ya se habían pedido.
        if (silent && _visits.length > page.items.length) {
          final fresh = {for (final v in page.items) v.id};
          _visits = [
            ...page.items,
            ..._visits.where((v) => !fresh.contains(v.id)),
          ];
        } else {
          _visits = page.items;
          _nextCursor = page.hasMore ? page.nextCursor : null;
        }
        _error = null;
      });
    } catch (e, st) {
      debugPrint('TechnicianVisitsScreen load failed: $e\n$st');
      if (mounted && !silent) {
        setState(() => _error = _message(e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      final page = await _api.listVisits(
        widget.technicianId,
        cursor: _nextCursor,
      );
      if (!mounted) return;
      setState(() {
        _visits = [..._visits, ...page.items];
        _nextCursor = page.hasMore ? page.nextCursor : null;
      });
    } catch (e, st) {
      debugPrint('TechnicianVisitsScreen loadMore failed: $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _message(Object e) =>
      e is ApiException ? e.message : 'No se pudieron cargar las visitas.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: ScreenTitle(
          icon: Icons.pin_drop_outlined,
          title: 'Visitas',
          subtitle: widget.technicianName,
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final outOfSite = _visits
        .where(
          (v) =>
              v.checkInStatus == 'FueraDeSitio' ||
              v.checkOutStatus == 'FueraDeSitio',
        )
        .length;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            NoteBox(
              icon: Icons.cloud_off_outlined,
              color: AppColors.signalRed,
              text: _error!,
            ),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
          if (_visits.isEmpty && _error == null)
            const EmptyHint(
              icon: Icons.pin_drop_outlined,
              text: 'Sin visitas registradas.',
            ),
          if (_visits.isNotEmpty) ...[
            StatRow(
              tiles: [
                StatTile(
                  icon: Icons.pin_drop_outlined,
                  value: '${_visits.length}',
                  label: _nextCursor == null ? 'Visitas' : 'Más recientes',
                ),
                StatTile(
                  icon: Icons.wrong_location_outlined,
                  value: '$outOfSite',
                  label: 'Fuera de sitio',
                  color: AppColors.signalRed,
                ),
                StatTile(
                  icon: Icons.timelapse,
                  value: '${_visits.where((v) => v.endTime == null).length}',
                  label: 'En curso',
                  color: AppColors.signalAmber,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final visit in _visits)
              _VisitCard(key: ValueKey(visit.id), visit: visit),
          ],
          if (_nextCursor != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: _loadingMore ? null : _loadMore,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: Text(
                  _loadingMore ? 'Cargando…' : 'Cargar visitas anteriores',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "01/12/2026 14:30"
String _dateTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(value.day)}/${two(value.month)}/${value.year} ${two(value.hour)}:${two(value.minute)}';
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({super.key, required this.visit});

  final TechnicianVisit visit;

  static Color _locationColor(String? status) => switch (status) {
    'EnSitio' => AppColors.signalBlue,
    'FueraDeSitio' => AppColors.signalRed,
    'SinUbicacion' => AppColors.signalAmber,
    _ => AppColors.inkSecondary,
  };

  @override
  Widget build(BuildContext context) {
    final route = visit.detailRoute;
    final end = visit.endTime;
    final duration = end == null
        ? null
        : formatDuration(visit.startTime, end) ?? 'Menos de 1 minuto';
    final place = [
      visit.clientLocationName,
      visit.cityName,
    ].nonNulls.join(' · ');
    final serial = [
      if (visit.assetSerialNumber != null) 'Serie ${visit.assetSerialNumber}',
      if (visit.assetArea != null && visit.assetArea!.isNotEmpty)
        'Área ${visit.assetArea}',
    ].join(' · ');
    final icon = switch (visit.kind) {
      'Ticket' => Icons.confirmation_number_outlined,
      'Mantenimiento' => Icons.build_outlined,
      _ => Icons.install_desktop_outlined,
    };

    return ClayCard(
      onTap: route == null ? null : () => context.push(route),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClayIconBadge(
                icon: icon,
                color: AppColors.signalBlue,
                size: 42,
                iconSize: 21,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      visit.kind,
                      style: const TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      visit.clientName ?? 'Cliente sin identificar',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    if (place.isNotEmpty)
                      Text(
                        place,
                        style: const TextStyle(
                          color: AppColors.inkSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                  ],
                ),
              ),
              if (route != null)
                const Icon(Icons.chevron_right, color: AppColors.inkSecondary),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (end == null) const StatusChip.technicianStatus('Ocupado'),
              if (visit.workStatus != null)
                StatusChip(value: visit.workStatus!),
              if (visit.priority != null) StatusChip.priority(visit.priority!),
            ],
          ),
          const SizedBox(height: 4),
          if (visit.workDescription != null &&
              visit.workDescription!.isNotEmpty)
            _Line(Icons.description_outlined, visit.workDescription!),
          if (visit.clientLocationAddress != null &&
              visit.clientLocationAddress!.isNotEmpty)
            _Line(Icons.place_outlined, visit.clientLocationAddress!),
          if (visit.machine != null || serial.isNotEmpty)
            _Line(
              Icons.print_outlined,
              [
                visit.machine ?? 'Equipo sin catalogar',
                serial,
              ].where((t) => t.isNotEmpty).join('\n'),
            ),
          const Divider(height: 20),
          _Line(
            Icons.login,
            'Llegada: ${_dateTime(visit.startTime)}\n'
            '${describeLocation(visit.checkInStatus, visit.checkInDistanceMeters)}',
            color: _locationColor(visit.checkInStatus),
          ),
          _Line(
            Icons.logout,
            end == null
                ? 'Salida: visita en curso'
                : 'Salida: ${_dateTime(end)}\n'
                      '${describeLocation(visit.checkOutStatus, visit.checkOutDistanceMeters)}',
            color: _locationColor(visit.checkOutStatus),
          ),
          if (duration != null)
            _Line(Icons.timer_outlined, 'En el sitio: $duration'),
          if (visit.counterValue != null)
            _Line(
              Icons.speed_outlined,
              'Contador registrado: ${visit.counterValue}',
            ),
          if (visit.signerName != null)
            _Line(
              Icons.draw_outlined,
              'Firmó: ${visit.signerName}'
              '${visit.signerRole == null || visit.signerRole!.isEmpty ? '' : ' (${visit.signerRole})'}',
            )
          else if (end != null)
            const _Line(Icons.draw_outlined, 'Sin firma del cliente'),
          if (end != null)
            _Line(
              Icons.photo_camera_outlined,
              visit.photoCount == 1
                  ? '1 foto de evidencia'
                  : '${visit.photoCount} fotos de evidencia',
            ),
          if (visit.reportedByName != null)
            _Line(
              Icons.person_outline,
              'Reportado por ${visit.reportedByName}',
            ),
          if (visit.notes != null && visit.notes!.isNotEmpty) ...[
            const SizedBox(height: 8),
            NoteBox(icon: Icons.notes, text: visit.notes!),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text, {this.color = AppColors.inkSecondary});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 13,
              height: 1.35,
            ).merge(AppTextStyles.tabularNumber),
          ),
        ),
      ],
    ),
  );
}
