import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:provider/provider.dart';

import '../../models/technician_schedule.dart';
import '../../services/api_client.dart';
import '../../state/technician_time_off_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/duration_label.dart';
import '../../widgets/clay_date_field.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/app_feedback.dart';

// Color por estado del período "fuera de la oficina" — espejo del criterio
// de TimeOff.statusLabel (models/technician_schedule.dart): anulado en rojo,
// en curso en ámbar (pide atención: el técnico no está disponible ahora),
// programado en azul brillante, terminado en gris.
Color _timeOffColor(String statusLabel) {
  switch (statusLabel) {
    case 'Anulado':
      return AppColors.signalRed;
    case 'En curso':
      return AppColors.signalAmber;
    case 'Programado':
      return AppColors.signalBlueBright;
    default:
      return AppColors.neutral;
  }
}

/// "Fuera de la oficina" de un técnico: permisos, vacaciones, incapacidades (no es un retiro). Misma disposición que
/// TechnicianTimeOffDialog.vue (formulario arriba, períodos abajo), con el total de la ausencia antes de guardar.
class TechnicianTimeOffScreen extends StatelessWidget {
  const TechnicianTimeOffScreen({
    super.key,
    required this.technicianId,
    this.technicianName,
  });

  final String technicianId;
  final String? technicianName;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) =>
          TechnicianTimeOffState(ApiClient.instance, technicianId)..load(),
      child: Scaffold(
        appBar: AppBar(
          title: ScreenTitle(
            icon: Icons.beach_access_outlined,
            title: 'Fuera de la oficina',
            subtitle: technicianName,
          ),
        ),
        body: const _Body(),
      ),
    );
  }
}

/// "01/12/2026 14:30"
String _dateTime(DateTime value) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(value.day)}/${two(value.month)}/${value.year} ${two(value.hour)}:${two(value.minute)}';
}

Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial) async {
  final now = DateTime.now();
  final first = now.subtract(const Duration(days: 1));
  final last = now.add(const Duration(days: 366));
  final date = await showDatePicker(
    context: context,
    initialDate: initial.isBefore(first)
        ? now
        : (initial.isAfter(last) ? last : initial),
    firstDate: first,
    lastDate: last,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

class _NewPeriodForm extends StatefulWidget {
  const _NewPeriodForm();

  @override
  State<_NewPeriodForm> createState() => _NewPeriodFormState();
}

class _NewPeriodFormState extends State<_NewPeriodForm> {
  DateTime? _startsAt;
  DateTime? _endsAt;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final picked = await _pickDateTime(context, _startsAt ?? DateTime.now());
    if (picked != null && mounted) setState(() => _startsAt = picked);
  }

  Future<void> _pickEnd() async {
    final picked = await _pickDateTime(
      context,
      _endsAt ?? _startsAt ?? DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _endsAt = picked);
  }

  Future<void> _save(DateTime startsAt, DateTime endsAt) async {
    FocusScope.of(context).unfocus();
    final reason = _reason.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<TechnicianTimeOffState>().add(
      startsAt: startsAt,
      endsAt: endsAt,
      reason: reason.isEmpty ? null : reason,
    );
    // Si falla, lo escrito se conserva para reintentar.
    if (error == null && mounted) {
      setState(() {
        _startsAt = null;
        _endsAt = null;
        _reason.clear();
      });
    }
    messenger.showSnackBar(
      appResultSnackBar(error, 'Técnico marcado fuera de la oficina.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<TechnicianTimeOffState>().busy;
    final startsAt = _startsAt;
    final endsAt = _endsAt;
    final total = startsAt == null || endsAt == null
        ? null
        : formatDuration(startsAt, endsAt);
    return FormSection(
      icon: Icons.event_busy_outlined,
      title: 'Marcar fuera de la oficina',
      fields: [
        const Text(
          'Permisos, vacaciones, incapacidades… No es un retiro. Mientras dure, el técnico no recibe asignaciones y '
          'su tiempo no cuenta para el SLA de clientes en horario de oficina.',
          style: TextStyle(
            color: AppColors.inkSecondary,
            fontSize: 12.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        ClayDateField(
          label: 'Inicio',
          value: startsAt == null ? 'Seleccionar' : _dateTime(startsAt),
          onTap: _pickStart,
        ),
        const SizedBox(height: 10),
        ClayDateField(
          label: 'Fin',
          value: endsAt == null ? 'Seleccionar' : _dateTime(endsAt),
          onTap: _pickEnd,
        ),
        if (startsAt != null && endsAt != null) ...[
          const SizedBox(height: 10),
          total == null
              ? const NoteBox(
                  icon: Icons.error_outline,
                  color: AppColors.signalRed,
                  text: 'El fin debe ser posterior al inicio.',
                )
              : NoteBox(icon: Icons.timelapse, text: 'Estará ausente $total.'),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: _reason,
          maxLength: 300,
          decoration: const InputDecoration(
            labelText: 'Motivo (opcional)',
            hintText: 'Vacaciones, permiso, cita médica…',
          ),
        ),
        const SizedBox(height: 4),
        FilledButton.icon(
          onPressed: busy || total == null
              ? null
              : () => _save(startsAt!, endsAt!),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          icon: const Icon(Icons.beach_access_outlined, size: 18),
          label: Text(busy ? 'Guardando…' : 'Marcar fuera'),
        ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body();

  Future<void> _cancel(
    BuildContext context,
    TechnicianTimeOffState state,
    TimeOff item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.isActive ? '¿Terminar ahora?' : '¿Anular período?'),
        content: Text(
          item.isActive
              ? 'El técnico vuelve a estar disponible desde ahora.'
              : 'Se anula este período fuera de la oficina.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final error = await state.cancel(item.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(appResultSnackBar(error, 'Listo.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<TechnicianTimeOffState>();
    return RefreshIndicator(
      onRefresh: state.load,
      // Column y no ListView perezoso: el formulario no pierde lo escrito al desplazarse.
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _NewPeriodForm(),
            SectionHeader(
              icon: Icons.history,
              title: 'Períodos',
              count: state.items.length,
            ),
            if (state.error != null) ...[
              NoteBox(
                icon: Icons.cloud_off_outlined,
                color: AppColors.signalRed,
                text: state.error!,
              ),
              TextButton.icon(
                onPressed: state.load,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
            if (state.loading && state.items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (state.items.isEmpty && state.error == null)
              const EmptyHint(
                icon: Icons.beach_access_outlined,
                text: 'Sin períodos registrados.',
              ),
            for (final item in state.items)
              _PeriodCard(
                item: item,
                onCancel: state.busy
                    ? null
                    : () => _cancel(context, state, item),
              ),
          ],
        ),
      ),
    );
  }
}

class _PeriodCard extends StatelessWidget {
  const _PeriodCard({required this.item, required this.onCancel});

  final TimeOff item;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final color = _timeOffColor(item.statusLabel);
    final total = formatDuration(item.startsAt, item.effectiveEndsAt);
    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FactRow(
            icon: Icons.event_busy_outlined,
            color: color,
            label: item.statusLabel,
            value: total ?? 'Sin tiempo de ausencia',
          ),
          FactRow(
            icon: Icons.login,
            color: color,
            label: 'Desde',
            value: _dateTime(item.startsAt),
          ),
          FactRow(
            icon: Icons.logout,
            color: color,
            label: 'Hasta',
            value: _dateTime(item.effectiveEndsAt),
          ),
          if (item.reason != null) ...[
            const SizedBox(height: 6),
            NoteBox(icon: Icons.notes, color: color, text: item.reason!),
          ],
          if (item.canCancel) ...[
            const SizedBox(height: 10),
            ActionBar(
              actions: [
                HeroAction(
                  icon: item.isActive
                      ? Icons.stop_circle_outlined
                      : Icons.cancel_outlined,
                  label: item.isActive ? 'Terminar' : 'Anular',
                  danger: true,
                  onTap: onCancel,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
