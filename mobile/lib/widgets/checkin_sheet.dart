import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/device_capture.dart';
import '../theme/app_theme.dart';
import 'checkout_bits.dart';
import 'machine_info_panel.dart';
import 'work_card_frame.dart';

/// Qué se va a atender: lo que el técnico confirma antes de abrir la visita.
class CheckInSubject {
  const CheckInSubject({
    required this.kind,
    required this.title,
    required this.clientName,
    this.serialNumber,
    this.locationName,
    this.cityName,
    this.area,
    this.detail,
    this.reopenReason,
  });

  /// "Ticket", "Mantenimiento" o "Instalación".
  final String kind;
  final String title;
  final String clientName;
  final String? serialNumber;
  final String? locationName;
  final String? cityName;
  final String? area;
  final String? detail;
  final String? reopenReason;
}

/// Confirmación de check-in, igual para todos los servicios. Nada se registra hasta tocar el botón, y si falla se
/// queda abierta con la foto para reintentar.
class CheckInSheet extends StatefulWidget {
  const CheckInSheet({
    super.key,
    required this.subject,
    required this.requiresPhoto,
    required this.onSubmit,
  });

  final CheckInSubject subject;
  final bool requiresPhoto;

  /// Devuelve un mensaje de error, o null si el check-in quedó registrado.
  final Future<String?> Function(XFile? photo) onSubmit;

  /// true cuando el check-in se registró; null o false si el técnico salió sin hacerlo.
  static Future<bool?> show(
    BuildContext context, {
    required CheckInSubject subject,
    required bool requiresPhoto,
    required Future<String?> Function(XFile? photo) onSubmit,
  }) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // Salir es solo con la X o "atrás": un toque afuera no debe botar la foto.
    isDismissible: false,
    enableDrag: false,
    backgroundColor: AppColors.claySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => CheckInSheet(
      subject: subject,
      requiresPhoto: requiresPhoto,
      onSubmit: onSubmit,
    ),
  );

  @override
  State<CheckInSheet> createState() => _CheckInSheetState();
}

class _CheckInSheetState extends State<CheckInSheet> {
  XFile? _photo;
  bool _submitting = false;
  String? _error;

  bool get _ready => !widget.requiresPhoto || _photo != null;

  Future<void> _takePhoto() async {
    final photo = await DeviceCapture.takePhoto();
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  Future<void> _submit() async {
    if (!_ready || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(_photo);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final subject = widget.subject;
    final media = MediaQuery.of(context);
    return PopScope(
      canPop: !_submitting,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.padding.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.92),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Check-in · ${subject.kind}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar sin hacer check-in',
                      icon: const Icon(Icons.close),
                      onPressed: _submitting
                          ? null
                          : () => Navigator.of(context).pop(false),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (subject.reopenReason != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: WorkCallout(
                            'Ticket reabierto. Faltó: ${subject.reopenReason}',
                            highlight: true,
                          ),
                        ),
                      CheckoutSection(
                        icon: Icons.print_outlined,
                        title: subject.title,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (subject.serialNumber != null)
                              Text(
                                'Serie ${subject.serialNumber}',
                                style: const TextStyle(
                                  color: AppColors.inkSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            const SizedBox(height: 8),
                            MachineInfoPanel(
                              clientName: subject.clientName,
                              locationName: subject.locationName,
                              cityName: subject.cityName,
                              area: subject.area,
                              lastMeterReading: null,
                              showCounter: false,
                              compact: true,
                            ),
                            if (subject.detail != null) ...[
                              const SizedBox(height: 10),
                              WorkCallout(subject.detail!),
                            ],
                          ],
                        ),
                      ),
                      if (widget.requiresPhoto)
                        CheckoutSection(
                          icon: Icons.photo_camera_outlined,
                          title: 'Foto antes de empezar',
                          required: true,
                          done: _photo != null,
                          child: PhotoTile(
                            photo: _photo,
                            label: 'Foto de la falla o del equipo *',
                            onTap: _takePhoto,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error ??
                          (_ready
                              ? 'Se registrará la hora y tu ubicación.'
                              : 'Falta: foto antes de empezar.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _error != null
                            ? AppColors.signalRed
                            : AppColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _ready && !_submitting ? _submit : null,
                        icon: const Icon(Icons.login, size: 18),
                        label: Text(
                          _submitting ? 'Registrando…' : 'Confirmar check-in',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
