import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/checkout_uploads.dart';
import '../models/counter_rules.dart';
import '../screens/signature_screen.dart';
import '../theme/app_theme.dart';
import '../models/maintenance_order.dart';
import '../models/pending_installation.dart';
import '../models/service_ticket.dart';
import '../models/inventory.dart';
import '../services/device_capture.dart';
import '../services/inventory_api.dart';
import '../services/technician_api.dart';
import 'animated_gradient_border.dart';
import 'clay_date_field.dart';
import 'parts_section.dart';
import 'work_card_frame.dart';

/// Hoja modal de check-out. Reglas de campos obligatorios espejo de
/// checkoutFormValid en MyWorkView.vue:
///   - Si "resolved" está apagado: no se exige nada, es un cierre parcial.
///   - Instalación + resolved: área, lectura de contador, FOTO DEL CONTADOR (se
///     sube como evidencia 'Contador' del activo), "mantenimiento de unidades
///     realizado" (sí/no) y firma del cliente son obligatorios.
///   - Orden + resolved: lectura de contador, foto del contador, foto "después"
///     y firma son obligatorias.
///   - Ticket + resolved: foto "después" y firma son obligatorias; el contador es
///     opcional salvo que entre las piezas haya un ítem de categoría Toner (ver
///     [checkoutRequiresCounter]), caso en que es obligatorio (también en órdenes
///     e instalaciones, donde ya lo es). Si el ticket es de un cliente externo
///     (sin activo catalogado), se ofrecen los campos opcionales de marca/modelo/contador.
/// Lo que devuelve la hoja: los datos del cierre y la foto "después" (obligatoria al resolver un ticket u
/// orden) y, en una orden, la foto del contador que respalda la lectura. Las fotos se suben en
/// MyWorkState.checkOut, no acá.
/// Además lleva la firma del cliente (PNG), obligatoria bajo la misma condición que la foto "después".
class CheckoutSubmission {
  const CheckoutSubmission(
    this.request,
    this.photo, [
    this.counterPhoto,
    this.signature,
    this.uploads,
  ]);

  final CheckOutRequest request;
  final XFile? photo;
  final XFile? counterPhoto;
  final SignatureResult? signature;

  /// Lo ya subido en intentos anteriores de esta misma hoja (para no repetir las fotos al reintentar).
  final CheckoutUploads? uploads;
}

/// La firma del cliente se exige al resolver un ticket, orden o instalación (no en cierres parciales).
bool checkoutRequiresSignature({
  required bool resolved,
  required bool hasTicket,
  required bool hasOrder,
  required bool hasInstallation,
}) => resolved && (hasTicket || hasOrder || hasInstallation);

/// La lectura de contador es obligatoria al resolver una orden o instalación, y en un ticket solo si entre las
/// piezas hay tóner (cambio o entrega de tóner). Con cierre parcial (resolved=false) nunca se exige.
bool checkoutRequiresCounter({
  required bool resolved,
  required bool hasOrder,
  required bool hasInstallation,
  required bool includesToner,
}) => resolved && (hasOrder || hasInstallation || includesToner);

/// La foto del contador se exige al resolver una orden o una instalación. En un ticket, solo si el equipo tiene
/// contrato vigente y se registró una lectura (con o sin cierre completo); sin contrato es opcional. El servidor
/// aplica la misma regla.
bool checkoutRequiresCounterPhoto({
  required bool resolved,
  required bool hasOrder,
  required bool hasInstallation,
  bool contractedTicket = false,
  bool hasCounterValue = false,
}) =>
    (resolved && (hasOrder || hasInstallation)) ||
    (contractedTicket && hasCounterValue);

/// ¿El texto habla de un cambio de tóner? (la descripción del ticket o lo que escribió el técnico en las notas.)
bool mentionsToner(Iterable<String?> texts) => texts.any(
  (t) =>
      t != null &&
      RegExp(r'(t[oó]ner|cartucho)', caseSensitive: false).hasMatch(t),
);

/// Al resolver un ticket que habla de tóner sin ninguna pieza se pregunta antes de cerrar: es el olvido más común y,
/// sin la pieza, el cambio no entra al inventario, al BI ni al historial del equipo.
bool checkoutNeedsTonerConfirmation({
  required bool resolved,
  required bool isTicket,
  required bool hasParts,
  String? description,
  String? notes,
}) => resolved && isTicket && !hasParts && mentionsToner([description, notes]);

class CheckoutSheet extends StatefulWidget {
  const CheckoutSheet({
    super.key,
    this.activeTicket,
    this.activeOrder,
    this.activeInstallation,
    required this.inventoryApi,
    required this.onSubmit,
  });

  /// Para el kit y la búsqueda de repuestos de "Piezas cambiadas".
  final InventoryApi inventoryApi;
  final ServiceTicket? activeTicket;
  final MaintenanceOrder? activeOrder;
  final PendingInstallation? activeInstallation;

  /// Qué hacer al confirmar: devuelve un mensaje de error, o null si el check-out quedó registrado.
  final Future<String?> Function(CheckoutSubmission submission) onSubmit;

  /// La hoja se queda abierta mientras se envía y, si falla, conserva todo lo llenado para reintentar. Devuelve true
  /// cuando el check-out se registró; false o null si el técnico salió sin enviar.
  static Future<bool?> show(
    BuildContext context, {
    required Future<String?> Function(CheckoutSubmission submission) onSubmit,
    required InventoryApi inventoryApi,
    ServiceTicket? activeTicket,
    MaintenanceOrder? activeOrder,
    PendingInstallation? activeInstallation,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      // Ni tocar afuera ni arrastrar cierran la hoja: salir pasa por _onBack, que protege lo llenado.
      isDismissible: false,
      enableDrag: false,
      // Opaco (clay), no glass: es un formulario de datos de cierre de
      // visita, no chrome decorativo — la regla del sistema es que texto
      // crítico nunca vive sobre una superficie translúcida.
      backgroundColor: AppColors.claySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      builder: (_) => CheckoutSheet(
        onSubmit: onSubmit,
        inventoryApi: inventoryApi,
        activeTicket: activeTicket,
        activeOrder: activeOrder,
        activeInstallation: activeInstallation,
      ),
    );
  }

  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  bool _resolved = true;
  final _notesController = TextEditingController();
  final _counterController = TextEditingController();
  final _areaController = TextEditingController();
  final _consumablesController = TextEditingController();
  final _externalBrandController = TextEditingController();
  final _externalModelController = TextEditingController();
  final _externalCounterController = TextEditingController();
  DateTime? _counterDate;
  bool _generalMaintenanceDone = false;
  // null = sin elegir aún; true = "mantenimiento de unidades realizado"
  // (revela el campo de insumos existentes); false = "insumos nuevos".
  bool? _unitsMaintenanceDone;
  XFile? _photo;
  XFile? _counterPhoto;
  SignatureResult? _signature;
  final _uploads = CheckoutUploads();
  bool _submitting = false;
  String? _error;
  // Piezas cambiadas (kit base marcado + repuestos). Solo tickets y órdenes; sin piezas se cierra normal.
  final _parts = PartsSelection();

  // Foto del resultado: obligatoria al resolver un ticket u orden (no una instalación).
  bool get _requiresPhoto =>
      _resolved && (widget.activeTicket != null || _hasOrder);

  bool get _requiresSignature => checkoutRequiresSignature(
    resolved: _resolved,
    hasTicket: widget.activeTicket != null,
    hasOrder: _hasOrder,
    hasInstallation: _hasInstallation,
  );

  // Foto del contador: respalda la lectura obligatoria al completar una orden o instalación.
  bool get _requiresCounterPhoto => checkoutRequiresCounterPhoto(
    resolved: _resolved,
    hasOrder: _hasOrder,
    hasInstallation: _hasInstallation,
    contractedTicket: _ticketUnderContract,
    hasCounterValue: int.tryParse(_counterController.text.trim()) != null,
  );

  // Ticket de un equipo con contrato vigente: ofrece la foto del contador (obligatoria en cuanto hay una lectura).
  bool get _ticketUnderContract =>
      widget.activeTicket?.assetUnderContract ?? false;

  // Contador obligatorio: orden/instalación, o ticket con tóner entre las piezas (si hay piezas que ofrecer).
  bool get _requiresCounter => checkoutRequiresCounter(
    resolved: _resolved,
    hasOrder: _hasOrder,
    hasInstallation: _hasInstallation,
    includesToner: _offersParts && _parts.includesToner,
  );

  // En tickets el contador es opcional (se ofrece salvo en equipos no catalogados, que ya tienen su bloque
  // propio) y se muestra siempre que el tóner lo vuelva obligatorio.
  bool get _showsCounterField =>
      _hasOrder ||
      _hasInstallation ||
      (widget.activeTicket != null && (!_isExternalTicket || _requiresCounter));

  bool get _counterOk =>
      !_requiresCounter || int.tryParse(_counterController.text.trim()) != null;

  // Tickets de clientes sin contrato (equipo sin catalogar): la foto del contador es opcional.
  bool get _offersOptionalCounterPhoto => _isExternalTicket;

  bool get _isExternalTicket => widget.activeTicket?.isExternal ?? false;
  bool get _hasOrder => widget.activeOrder != null;
  bool get _hasInstallation => widget.activeInstallation != null;

  // Las instalaciones no llevan piezas (el servidor responde 409 si se envían).
  bool get _offersParts =>
      !_hasInstallation && (widget.activeTicket != null || _hasOrder);

  // El kit base solo aplica a órdenes que incluyen cambio de consumibles.
  bool get _loadsKit => _hasOrder && widget.activeOrder!.includesConsumables;

  String? get _partsAssetId =>
      widget.activeOrder?.assetId ?? widget.activeTicket?.assetId;

  // Respaldo para cuando el ticket es de un equipo no catalogado (sin _partsAssetId): la sede del
  // ticket sigue conociéndose, así que el saldo se resuelve por su zona en vez de caer directo a la
  // bodega principal — ver InventoryConsumptionService.ResolveSourceAsync, backend.
  String? get _partsClientLocationId =>
      _partsAssetId == null ? widget.activeTicket?.clientLocationId : null;

  // Restringe el selector de fecha a la vigencia del contrato cuando se conoce (instalaciones) — evita
  // que el técnico elija una fecha que el backend va a rechazar de todos modos. Fuera de ese caso
  // (órdenes, tickets) no hay contrato a la mano en el cliente, así que se deja el rango histórico
  // amplio de siempre.
  DateTime get _firstCounterDate =>
      widget.activeInstallation?.contractStartDate ?? DateTime(2020);
  DateTime get _lastCounterDate =>
      widget.activeInstallation?.contractEndDate ??
      DateTime.now().add(const Duration(days: 1));

  // Piezas seleccionadas sin saldo suficiente (también en un cierre parcial, que las descuenta igual).
  List<String> get _shortages => _offersParts ? _parts.shortages : const [];

  bool get _isValid {
    if (_shortages.isNotEmpty) return false;
    // Antes del cierre parcial: con contrato y una lectura, el servidor exige la foto también al pausar.
    if (_requiresCounterPhoto && _counterPhoto == null) return false;
    if (!_resolved) return true;
    if (_requiresSignature && _signature == null) return false;
    if (!_counterOk) return false;
    if (_showsCounterField &&
        isCounterBelowLast(_counterController.text, _lastCounter)) {
      return false;
    }
    if (_hasInstallation) {
      return _areaController.text.trim().isNotEmpty &&
          _unitsMaintenanceDone != null;
    }
    if (_hasOrder) return _photo != null;
    return !_requiresPhoto || _photo != null;
  }

  // Último contador registrado de la máquina del servicio (instalación, orden o ticket). Se muestra como texto de ayuda
  // dentro del campo (se borra al escribir); no se precarga, así el técnico siempre digita la lectura real.
  num? get _lastCounter =>
      widget.activeInstallation?.lastMeterReading ??
      widget.activeOrder?.lastMeterReading ??
      widget.activeTicket?.lastMeterReading;

  String get _lastCounterHint => lastCounterText(_lastCounter);

  @override
  void initState() {
    super.initState();
    // Marcar/agregar piezas puede volver obligatorio el contador (tóner): refresca el botón y las etiquetas.
    _parts.addListener(_onPartsChanged);
  }

  void _onPartsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _notesController.dispose();
    _counterController.dispose();
    _areaController.dispose();
    _consumablesController.dispose();
    _externalBrandController.dispose();
    _externalModelController.dispose();
    _externalCounterController.dispose();
    _parts.removeListener(_onPartsChanged);
    _parts.dispose();
    super.dispose();
  }

  // ¿Hay algo llenado que se perdería al salir? (comentarios, lecturas, fotos, firma o piezas.)
  bool get _dirty =>
      _notesController.text.trim().isNotEmpty ||
      _counterController.text.trim().isNotEmpty ||
      _areaController.text.trim().isNotEmpty ||
      _consumablesController.text.trim().isNotEmpty ||
      _externalBrandController.text.trim().isNotEmpty ||
      _externalModelController.text.trim().isNotEmpty ||
      _externalCounterController.text.trim().isNotEmpty ||
      _photo != null ||
      _counterPhoto != null ||
      _signature != null ||
      (_offersParts && _parts.toUsedParts().isNotEmpty);

  // El botón "atrás" del teléfono, el gesto de volver y la X de la hoja pasan por aquí. Con el teclado abierto solo se
  // oculta el teclado; con datos llenados se pide confirmación antes de salir; la hoja nunca se cierra sola.
  Future<void> _onBack() async {
    if (_submitting) return;
    if (MediaQuery.of(context).viewInsets.bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (!_dirty) {
      Navigator.of(context).pop(false);
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Salir del check-out?'),
        content: const Text(
          'Perderás lo que ya llenaste: comentarios, fotos, firma y piezas. '
          'La visita seguirá abierta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Seguir aquí'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _submit() async {
    if (!_isValid || _submitting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (checkoutNeedsTonerConfirmation(
      resolved: _resolved,
      isTicket: widget.activeTicket != null,
      hasParts: _offersParts && _parts.toUsedParts().isNotEmpty,
      description: widget.activeTicket?.description,
      notes: _notesController.text,
    )) {
      final close = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('¿No cambiaste ningún tóner?'),
          content: const Text(
            'Este ticket habla de un cambio de tóner, pero no agregaste ninguna pieza. '
            'Sin la pieza, el cambio no queda en el inventario, en el BI de tóner ni en el historial del equipo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Volver y agregarla'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Cerrar sin pieza'),
            ),
          ],
        ),
      );
      if (close != true || !mounted) return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(_buildSubmission());
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      // Se queda abierta con todo intacto: el técnico corrige (por ejemplo, quita la pieza sin stock) y reintenta.
      setState(() {
        _submitting = false;
        _error = error;
      });
    }
  }

  CheckoutSubmission _buildSubmission() {
    return CheckoutSubmission(
      CheckOutRequest(
        resolved: _resolved,
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
        area: _hasInstallation && _areaController.text.trim().isNotEmpty
            ? _areaController.text.trim()
            : null,
        initialCounterValue: int.tryParse(_counterController.text.trim()),
        initialCounterDate: _counterDate,
        generalMaintenanceDone: _hasInstallation
            ? _generalMaintenanceDone
            : null,
        unitsMaintenanceDone: _hasInstallation ? _unitsMaintenanceDone : null,
        existingConsumablesPrints:
            _hasInstallation && _unitsMaintenanceDone == true
            ? int.tryParse(_consumablesController.text.trim())
            : null,
        externalAssetBrand:
            _isExternalTicket && _externalBrandController.text.trim().isNotEmpty
            ? _externalBrandController.text.trim()
            : null,
        externalAssetModel:
            _isExternalTicket && _externalModelController.text.trim().isNotEmpty
            ? _externalModelController.text.trim()
            : null,
        externalAssetCounter: _isExternalTicket
            ? int.tryParse(_externalCounterController.text.trim())
            : null,
        parts: _offersParts ? _parts.toUsedParts() : const [],
      ),
      _requiresPhoto ? _photo : null,
      (_requiresCounterPhoto ||
              _ticketUnderContract ||
              _offersOptionalCounterPhoto)
          ? _counterPhoto
          : null,
      _requiresSignature ? _signature : null,
      _uploads,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Padding(
        // viewInsets.bottom cubre el teclado; padding.bottom cubre la barra de
        // navegación/gestos del teléfono (los showModalBottomSheet no la
        // respetan solos) — sin esto último, "Confirmar check-out" queda
        // tapado en celulares con navegación por gestos.
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom:
              MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).padding.bottom +
              16,
        ),
        child: StatefulBuilder(
          builder: (context, setModalState) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Check-out',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Salir del check-out',
                        icon: const Icon(Icons.close),
                        onPressed: _submitting ? null : _onBack,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('¿Quedó terminado?'),
                    subtitle: Text(
                      _resolved
                          ? 'Se marcará como resuelto/completado.'
                          : 'Cierre parcial — puedes retomarlo más tarde.',
                    ),
                    value: _resolved,
                    onChanged: (v) => setModalState(() => _resolved = v),
                  ),
                  if (_requiresPhoto) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final photo = await DeviceCapture.takePhoto();
                            if (photo != null) {
                              setModalState(() => _photo = photo);
                            }
                          },
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _photo == null
                                ? 'Foto del resultado *'
                                : 'Cambiar foto',
                          ),
                        ),
                        if (_photo != null) ...[
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.check_circle,
                            color: AppColors.signalBlue,
                          ),
                          const SizedBox(width: 4),
                          const Text('Foto lista'),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  TextField(
                    controller: _notesController,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      labelText: 'Notas (opcional)',
                    ),
                  ),
                  if (_hasInstallation) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _areaController,
                      maxLength: 150,
                      onChanged: (_) => setModalState(() {}),
                      decoration: InputDecoration(
                        labelText: _resolved
                            ? 'Área de instalación *'
                            : 'Área (opcional)',
                      ),
                    ),
                  ],
                  if (_showsCounterField) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _counterController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setModalState(() {}),
                      decoration: InputDecoration(
                        labelText: _requiresCounter
                            ? 'Lectura de contador *'
                            : 'Lectura de contador (opcional)',
                        hintText: _lastCounterHint,
                        errorText: counterError(
                          _counterController.text,
                          _lastCounter,
                        ),
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                      ),
                    ),
                    if (_requiresCounterPhoto || _ticketUnderContract) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              final photo = await DeviceCapture.takePhoto();
                              if (photo != null) {
                                setModalState(() => _counterPhoto = photo);
                              }
                            },
                            icon: const Icon(
                              Icons.photo_camera_outlined,
                              size: 18,
                            ),
                            label: Text(
                              _counterPhoto == null
                                  ? (_requiresCounterPhoto
                                        ? 'Foto del contador *'
                                        : 'Foto del contador (obligatoria con lectura)')
                                  : 'Cambiar foto',
                            ),
                          ),
                          if (_counterPhoto != null) ...[
                            const SizedBox(width: 12),
                            const Icon(
                              Icons.check_circle,
                              color: AppColors.signalBlue,
                            ),
                            const SizedBox(width: 4),
                            const Text('Foto lista'),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (_hasInstallation &&
                        widget.activeInstallation?.contractStartDate != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          widget.activeInstallation!.contractEndDate != null
                              ? 'Debe estar dentro del contrato: '
                                    '${_firstCounterDate.toIso8601String().split('T').first} a '
                                    '${_lastCounterDate.toIso8601String().split('T').first}'
                              : 'Debe ser a partir del ${_firstCounterDate.toIso8601String().split('T').first} (inicio del contrato)',
                          style: const TextStyle(
                            color: AppColors.inkSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ClayDateField(
                      label: 'Fecha de la lectura (opcional)',
                      value: _counterDate == null
                          ? 'Sin definir'
                          : _counterDate!.toIso8601String().split('T').first,
                      onTap: () async {
                        final firstDate = _firstCounterDate;
                        final lastDate = _lastCounterDate;
                        var initialDate = _counterDate ?? DateTime.now();
                        if (initialDate.isBefore(firstDate)) {
                          initialDate = firstDate;
                        }
                        if (initialDate.isAfter(lastDate)) {
                          initialDate = lastDate;
                        }
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: initialDate,
                          firstDate: firstDate,
                          lastDate: lastDate,
                        );
                        if (picked != null) {
                          setModalState(() => _counterDate = picked);
                        }
                      },
                    ),
                  ],
                  if (_hasInstallation) ...[
                    const Divider(height: 24, color: AppColors.neutralSoft),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('¿Mantenimiento general realizado?'),
                      value: _generalMaintenanceDone,
                      onChanged: (v) =>
                          setModalState(() => _generalMaintenanceDone = v),
                    ),
                    Text(
                      '¿Mantenimiento de unidades realizado, o se dejaron insumos nuevos? *',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: RadioListTile<bool>(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Unidades',
                              style: TextStyle(fontSize: 13),
                            ),
                            value: true,
                            // ignore: deprecated_member_use
                            groupValue: _unitsMaintenanceDone,
                            // ignore: deprecated_member_use
                            onChanged: (v) =>
                                setModalState(() => _unitsMaintenanceDone = v),
                          ),
                        ),
                        Expanded(
                          child: RadioListTile<bool>(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Insumos nuevos',
                              style: TextStyle(fontSize: 13),
                            ),
                            value: false,
                            // ignore: deprecated_member_use
                            groupValue: _unitsMaintenanceDone,
                            // ignore: deprecated_member_use
                            onChanged: (v) =>
                                setModalState(() => _unitsMaintenanceDone = v),
                          ),
                        ),
                      ],
                    ),
                    if (_unitsMaintenanceDone == true) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _consumablesController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Impresiones de insumos existentes',
                        ),
                      ),
                    ],
                  ],
                  if (_isExternalTicket) ...[
                    const Divider(height: 24, color: AppColors.neutralSoft),
                    const Text(
                      'Equipo del cliente (no catalogado) — opcional',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _externalBrandController,
                      maxLength: 100,
                      decoration: const InputDecoration(labelText: 'Marca'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _externalModelController,
                      maxLength: 150,
                      decoration: const InputDecoration(labelText: 'Modelo'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _externalCounterController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Contador'),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final photo = await DeviceCapture.takePhoto();
                            if (photo != null) {
                              setModalState(() => _counterPhoto = photo);
                            }
                          },
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _counterPhoto == null
                                ? 'Foto del contador (opcional)'
                                : 'Cambiar foto',
                          ),
                        ),
                        if (_counterPhoto != null) ...[
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.check_circle,
                            color: AppColors.signalBlue,
                          ),
                          const SizedBox(width: 4),
                          const Text('Foto lista'),
                        ],
                      ],
                    ),
                  ],
                  if (_offersParts && !_resolved)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Cierre parcial: las piezas marcadas abajo se descuentan ahora.',
                        style: TextStyle(
                          color: AppColors.signalAmber,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (_offersParts &&
                      _resolved &&
                      (widget.activeTicket?.requiredParts.isNotEmpty ?? false))
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: WorkCallout(
                        'Piezas obligatorias de este ticket:\n${widget.activeTicket!.requiredPartsBullets}',
                        highlight: true,
                      ),
                    ),
                  if (_offersParts)
                    PartsSection(
                      selection: _parts,
                      api: widget.inventoryApi,
                      assetId: _partsAssetId,
                      clientLocationId: _partsClientLocationId,
                      loadKit: _loadsKit,
                      requiredParts: _resolved
                          ? (widget.activeTicket?.requiredParts ?? const [])
                          : const [],
                    ),
                  if (_requiresSignature) ...[
                    const Divider(height: 24, color: AppColors.neutralSoft),
                    const Text(
                      'Firma del cliente *',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    if (_signature != null) ...[
                      Container(
                        height: 100,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.neutralSoft),
                        ),
                        child: Image.memory(
                          _signature!.png,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_signature!.signerName} - ${_signature!.signerRole}',
                        style: const TextStyle(
                          color: AppColors.inkSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    OutlinedButton.icon(
                      onPressed: () async {
                        final result = await SignatureScreen.show(context);
                        if (result != null) {
                          setModalState(() => _signature = result);
                        }
                      },
                      icon: const Icon(Icons.draw_outlined, size: 18),
                      label: Text(
                        _signature == null
                            ? 'Recoger firma'
                            : 'Volver a firmar',
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  AnimatedGradientBorder(
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _isValid && !_submitting ? _submit : null,
                        child: Text(
                          _submitting ? 'Enviando…' : 'Confirmar check-out',
                        ),
                      ),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.signalRed,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  if (!_isValid)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _shortages.isNotEmpty
                            ? 'Sin stock suficiente de: ${_shortages.join(', ')}. Quita esas piezas, baja la cantidad o espera a que repongan.'
                            : widget.activeTicket != null &&
                                  _requiresCounterPhoto &&
                                  _counterPhoto == null
                            ? 'Toma la foto del contador: es obligatoria porque registraste una lectura en un equipo con contrato.'
                            : _hasInstallation
                            ? 'Completa área, lectura y foto del contador, tipo de mantenimiento y firma del cliente para cerrar esta instalación.'
                            : _hasOrder
                            ? 'Completa la lectura, las fotos y la firma del cliente para cerrar esta orden.'
                            : _requiresCounter
                            ? 'Ingresa la lectura del contador (obligatoria con tóner) y recoge la firma del cliente.'
                            : 'Recoge la firma del cliente para continuar.',
                        style: const TextStyle(
                          color: AppColors.signalRed,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
