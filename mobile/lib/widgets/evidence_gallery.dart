import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/evidence.dart';
import '../services/api_client.dart';
import '../services/evidence_api.dart';
import '../services/realtime_service.dart';
import '../theme/app_theme.dart';

/// Fotos de evidencia (antes / después) de un ticket u orden, solo para el staff.
class EvidenceGallery extends StatefulWidget {
  const EvidenceGallery({super.key, this.ticketId, this.orderId, this.assetId});

  final String? ticketId;
  final String? orderId;
  final String? assetId;

  @override
  State<EvidenceGallery> createState() => _EvidenceGalleryState();
}

class _EvidenceGalleryState extends State<EvidenceGallery> {
  bool _loading = true;
  String? _error;
  // Bytes nulos = archivo borrado por la política de retención (AUDIT.md H-44): se muestra un recuadro.
  final List<(EvidenceItem, Uint8List?)> _photos = [];
  late final VoidCallback _unsubscribe;

  @override
  void initState() {
    super.initState();
    _load();
    // Una foto nueva del técnico aparece sola. No filtramos por ticket/orden porque el aviso no lleva ese
    // dato (solo el id de la evidencia); recargar la galería visible es barato.
    _unsubscribe = RealtimeService.instance.subscribe([
      'Evidence',
    ], (_) => _load());
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  Future<void> _load() async {
    final api = EvidenceApi(ApiClient.instance);
    try {
      final items = await api.list(
        ticketId: widget.ticketId,
        orderId: widget.orderId,
        assetId: widget.assetId,
      );
      final photos = await Future.wait(
        // Una foto purgada no se pide: daría 404 y, con Future.wait, tumbaría la galería entera.
        items.map(
          (e) async => (e, e.isPurged ? null : await api.content(e.id)),
        ),
      );
      if (!mounted) return;
      setState(() {
        _photos
          ..clear()
          ..addAll(photos);
        _loading = false;
      });
    } catch (e, st) {
      debugPrint('EvidenceGallery load failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _error = e is ApiException
            ? e.message
            : 'No se pudo cargar la evidencia.';
        _loading = false;
      });
    }
  }

  void _open(Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(child: Image.memory(bytes)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: LinearProgressIndicator(),
      );
    }
    if (_error != null) {
      return Text(_error!, style: const TextStyle(color: AppColors.signalRed));
    }
    if (_photos.isEmpty) {
      return Text(
        widget.assetId != null
            ? 'Sin evidencia de instalación.'
            : 'Todavía no hay fotos de evidencia.',
        style: TextStyle(color: AppColors.inkSecondary),
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final (item, bytes) in _photos)
          GestureDetector(
            onTap: bytes == null ? null : () => _open(bytes),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: bytes == null
                      ? Container(
                          width: 140,
                          height: 105,
                          color: AppColors.inkSecondary.withValues(alpha: 0.12),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(8),
                          child: const Text(
                            'Foto eliminada por la política de retención',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.inkSecondary,
                            ),
                          ),
                        )
                      : Image.memory(
                          bytes,
                          width: 140,
                          height: 105,
                          fit: BoxFit.cover,
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  switch (item.kind) {
                    'Antes' => 'Antes',
                    'Contador' => 'Contador',
                    'Firma' => 'Firma del cliente',
                    _ => 'Después',
                  },
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                if (item.kind == 'Firma' && item.signerLabel != null)
                  SizedBox(
                    width: 140,
                    child: Text(
                      item.signerLabel!,
                      style: const TextStyle(
                        color: AppColors.inkSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
