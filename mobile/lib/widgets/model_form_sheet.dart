import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/asset_model.dart';
import '../models/rental_retirement.dart';
import '../theme/app_theme.dart';
import 'detail_kit.dart';
import 'sheet_frame.dart';

/// Lo que se envía al crear o editar un modelo de equipo.
class ModelFormData {
  const ModelFormData({
    required this.name,
    required this.generalPrintThreshold,
    required this.generalMonthsInterval,
    required this.unitsPrintThreshold,
    required this.unitsMonthsInterval,
    required this.consumablesPrintThreshold,
    required this.rentalRetirementPrintThreshold,
    required this.rentalRetirementWarningPrints,
  });

  final String name;
  final int generalPrintThreshold;
  final int generalMonthsInterval;
  final int unitsPrintThreshold;
  final int unitsMonthsInterval;
  final int consumablesPrintThreshold;
  final int? rentalRetirementPrintThreshold;
  final int rentalRetirementWarningPrints;
}

/// Hoja de "Nuevo modelo" / "Editar modelo". Devuelve true si se guardó; si [onSave] devuelve un error se queda
/// abierta con lo escrito.
class ModelFormSheet extends StatefulWidget {
  const ModelFormSheet({super.key, required this.onSave, this.existing});

  final AssetModel? existing;
  final Future<String?> Function(ModelFormData data) onSave;

  static Future<bool> show(
    BuildContext context, {
    required Future<String?> Function(ModelFormData data) onSave,
    AssetModel? existing,
  }) async {
    final saved = await showAppSheet<bool>(
      context,
      (_) => ModelFormSheet(existing: existing, onSave: onSave),
    );
    return saved ?? false;
  }

  @override
  State<ModelFormSheet> createState() => _ModelFormSheetState();
}

class _ModelFormSheetState extends State<ModelFormSheet> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _generalPrints = _number(widget.existing?.generalPrintThreshold);
  late final _generalMonths = _number(widget.existing?.generalMonthsInterval);
  late final _unitsPrints = _number(widget.existing?.unitsPrintThreshold);
  late final _unitsMonths = _number(widget.existing?.unitsMonthsInterval);
  late final _consumables = _number(widget.existing?.consumablesPrintThreshold);
  late final _rental = _number(widget.existing?.rentalRetirementPrintThreshold);
  late final _warning = _number(
    widget.existing?.rentalRetirementWarningPrints ??
        defaultRentalRetirementWarningPrints,
  );

  bool _submitting = false;
  String? _error;

  static TextEditingController _number(int? value) =>
      TextEditingController(text: value?.toString());

  @override
  void dispose() {
    for (final c in [
      _name,
      _generalPrints,
      _generalMonths,
      _unitsPrints,
      _unitsMonths,
      _consumables,
      _rental,
      _warning,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Entero mayor que cero, o null (el servidor no acepta otra cosa).
  static int? _positive(TextEditingController c) {
    final n = int.tryParse(c.text.trim());
    return n != null && n > 0 ? n : null;
  }

  bool get _hasRentalLimit => _rental.text.trim().isNotEmpty;

  String? get _pending {
    final missing = [
      if (_name.text.trim().isEmpty) 'nombre',
      if (_positive(_generalPrints) == null ||
          _positive(_generalMonths) == null)
        'mantenimiento general',
      if (_positive(_unitsPrints) == null || _positive(_unitsMonths) == null)
        'unidades',
      if (_positive(_consumables) == null) 'insumos',
      if (_hasRentalLimit &&
          (_positive(_rental) == null || _positive(_warning) == null))
        'salida de alquiler',
    ];
    return missing.isEmpty ? null : 'Falta: ${missing.join(', ')}.';
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onSave(
      ModelFormData(
        name: _name.text.trim(),
        generalPrintThreshold: _positive(_generalPrints)!,
        generalMonthsInterval: _positive(_generalMonths)!,
        unitsPrintThreshold: _positive(_unitsPrints)!,
        unitsMonthsInterval: _positive(_unitsMonths)!,
        consumablesPrintThreshold: _positive(_consumables)!,
        rentalRetirementPrintThreshold: _positive(_rental),
        // Sin límite el aviso no se muestra, pero el servidor lo exige igual.
        rentalRetirementWarningPrints:
            _positive(_warning) ?? defaultRentalRetirementWarningPrints,
      ),
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  Widget _field(
    TextEditingController controller, {
    required String label,
    String? suffix,
    String? errorText,
  }) {
    return TextField(
      controller: controller,
      enabled: !_submitting,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(9),
      ],
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        errorText: errorText,
      ),
    );
  }

  /// Explicación gris de cada bloque.
  Widget _hint(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.inkSecondary,
        fontSize: 12.5,
        height: 1.35,
      ),
    ),
  );

  /// Cómo queda la regla con lo escrito, en una frase.
  Widget _summary(String? text) {
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: NoteBox(icon: Icons.event_repeat, text: text),
    );
  }

  Widget _timedSection({
    required IconData icon,
    required String title,
    required String explanation,
    required TextEditingController prints,
    required TextEditingController months,
  }) {
    final p = _positive(prints);
    final m = _positive(months);
    return FormSection(
      icon: icon,
      title: title,
      fields: [
        _hint(explanation),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: _field(prints, label: 'Cada *', suffix: 'impr.'),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _field(months, label: 'O cada *', suffix: 'meses'),
            ),
          ],
        ),
        _summary(
          p == null || m == null
              ? null
              : 'Cada ${formatPrintsEsCo(p)} impresiones o cada '
                    '${m == 1 ? 'mes' : '$m meses'}, lo que llegue primero.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final consumables = _positive(_consumables);
    final rental = _positive(_rental);
    final warning = _positive(_warning);
    return SheetForm(
      icon: Icons.print_outlined,
      title: widget.existing == null ? 'Nuevo modelo' : 'Editar modelo',
      description: 'Define cada cuánto les toca mantenimiento a sus equipos.',
      error: _error,
      pending: _pending,
      submitting: _submitting,
      onSubmit: _submit,
      submitLabel: widget.existing == null ? 'Crear modelo' : 'Guardar cambios',
      children: [
        FormSection(
          icon: Icons.badge_outlined,
          title: 'Modelo',
          fields: [
            TextField(
              controller: _name,
              enabled: !_submitting,
              autofocus: widget.existing == null,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Nombre *'),
            ),
          ],
        ),
        _timedSection(
          icon: Icons.build_outlined,
          title: 'Mantenimiento general',
          explanation: 'La revisión completa del equipo.',
          prints: _generalPrints,
          months: _generalMonths,
        ),
        _timedSection(
          icon: Icons.settings_outlined,
          title: 'Unidades',
          explanation: 'El mantenimiento de las unidades internas del equipo.',
          prints: _unitsPrints,
          months: _unitsMonths,
        ),
        FormSection(
          icon: Icons.water_drop_outlined,
          title: 'Insumos',
          fields: [
            _hint('Cambio de insumos. Aquí solo cuentan las impresiones.'),
            _field(_consumables, label: 'Cada *', suffix: 'impr.'),
            _summary(
              consumables == null
                  ? null
                  : 'Cada ${formatPrintsEsCo(consumables)} impresiones.',
            ),
          ],
        ),
        FormSection(
          icon: Icons.event_busy_outlined,
          title: 'Salida de alquiler (opcional)',
          fields: [
            _hint(
              'Solo informa: avisa cuando el contador total del equipo se '
              'acerca al límite. Déjalo vacío si no tiene límite.',
            ),
            _field(
              _rental,
              label: 'Límite del contador total',
              suffix: 'impr.',
              errorText: _hasRentalLimit && rental == null
                  ? 'Debe ser mayor que 0.'
                  : null,
            ),
            if (_hasRentalLimit) ...[
              const SizedBox(height: 12),
              _field(
                _warning,
                label: 'Avisar cuando falten *',
                suffix: 'impr.',
                errorText: warning == null ? 'Debe ser mayor que 0.' : null,
              ),
              _summary(
                rental == null || warning == null
                    ? null
                    : rentalThresholdSummary(rental, warning),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
