import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/role_names.dart';
import '../../models/technician_schedule.dart';
import '../../services/api_client.dart';
import '../../state/auth_state.dart';
import '../../state/holidays_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/app_feedback.dart';
import '../common/placeholder_screen.dart';

const _months = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];
const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];

String _formatDate(String yyyyMmDd) {
  final d = DateTime.parse(yyyyMmDd);
  return '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String _twoDigits(int n) => n.toString().padLeft(2, '0');
String _isoDate(DateTime d) =>
    '${d.year}-${_twoDigits(d.month)}-${_twoDigits(d.day)}';

/// Cierre de la empresa (ámbar) > legal trabajado (azul) > legal normal
/// (neutral) — mismo orden de prioridad que el `tag` ya calculado más abajo.
IconData _holidayIcon(Holiday h) {
  if (h.source == 'custom') return Icons.event_busy_outlined;
  if (h.isWorkingDay) return Icons.event_available_outlined;
  return Icons.event_outlined;
}

Color _holidayColor(Holiday h) {
  if (h.source == 'custom') return AppColors.signalAmber;
  if (h.isWorkingDay) return AppColors.signalBlue;
  return AppColors.neutral;
}

/// Festivos de Colombia (calculados) y cierres de la empresa — espejo de
/// HolidaysView.vue. Agregar/quitar ajustes es RoleNames.Administrador
/// únicamente en el backend (ni Coordinador ni Técnico pueden, igual que en
/// la web); el Coordinador lo ve en solo lectura, con un aviso que lo dice.
class HolidaysScreen extends StatelessWidget {
  const HolidaysScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final canEdit = context.read<AuthState>().hasRole(RoleNames.administrador);
    return ChangeNotifierProvider(
      create: (_) => HolidaysState(ApiClient.instance)..load(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: _HolidaysBody(canEdit: canEdit),
      ),
    );
  }
}

class _HolidaysBody extends StatelessWidget {
  const _HolidaysBody({required this.canEdit});

  final bool canEdit;

  Future<bool> _confirm(
    BuildContext context,
    String message,
    String action,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _addClosure(BuildContext context, HolidaysState state) async {
    final closure = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.claySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _ClosureSheet(),
    );
    if (closure == null || !context.mounted) return;
    final error = await state.addClosure(closure.$1, closure.$2);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(error, 'Día no laborable agregado.'));
  }

  Future<void> _markWorking(
    BuildContext context,
    HolidaysState state,
    Holiday h,
  ) async {
    final ok = await _confirm(
      context,
      '¿Tratar el ${_formatDate(h.date)} (${h.name}) como día laborable?',
      'Marcar laborable',
    );
    if (!ok || !context.mounted) return;
    final error = await state.markWorking(h);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(error, 'Ajuste guardado.'));
  }

  Future<void> _removeOverride(
    BuildContext context,
    HolidaysState state,
    Holiday h,
  ) async {
    final ok = await _confirm(
      context,
      '¿Quitar el ajuste del ${_formatDate(h.date)} (${h.name})?',
      'Quitar ajuste',
    );
    if (!ok || !context.mounted) return;
    final error = await state.removeOverride(h);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(error, 'Ajuste eliminado.'));
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<HolidaysState>(
      builder: (context, state, _) {
        final thisYear = DateTime.now().year;
        final holidays = state.holidays;
        final closures = holidays.where((h) => h.source == 'custom').length;
        final worked = holidays
            .where((h) => h.source != 'custom' && h.isWorkingDay)
            .length;
        return RefreshIndicator(
          onRefresh: state.load,
          // Todo en una sola lista: la cabecera se desplaza y nada se desborda en pantallas bajas.
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final year in [
                    thisYear - 1,
                    thisYear,
                    thisYear + 1,
                    thisYear + 2,
                  ])
                    ClayChoiceChip(
                      label: Text('$year'),
                      selected: state.year == year,
                      onSelected: (_) => state.load(year),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              StatRow(
                tiles: [
                  StatTile(
                    icon: Icons.event_outlined,
                    value: '${holidays.length - closures - worked}',
                    label: 'Festivos legales',
                    color: AppColors.neutral,
                  ),
                  StatTile(
                    icon: Icons.event_busy_outlined,
                    value: '$closures',
                    label: 'Cierres de la empresa',
                    color: AppColors.signalAmber,
                  ),
                  StatTile(
                    icon: Icons.event_available_outlined,
                    value: '$worked',
                    label: 'Festivos trabajados',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (canEdit)
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: state.saving
                        ? null
                        : () => _addClosure(context, state),
                    icon: const Icon(Icons.add),
                    label: const Text('Agregar día no laborable'),
                  ),
                )
              else
                const NoteBox(
                  icon: Icons.lock_outline,
                  text:
                      'Solo consulta: agregar días no laborables o marcarlos como '
                      'laborables lo hace un Administrador.',
                ),
              const SizedBox(height: 10),
              const Text(
                'En estos días no cuentan horas de SLA para clientes en horario de oficina ni se asignan técnicos. '
                'Los clientes 24/7 no se ven afectados.',
                style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
              ),
              const SizedBox(height: 6),
              if (state.loading && holidays.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (state.error != null) ...[
                PlaceholderScreen.error(state.error!),
                Center(
                  child: TextButton.icon(
                    onPressed: state.load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ),
              ] else if (holidays.isEmpty)
                EmptyHint(
                  icon: Icons.event_outlined,
                  text: 'No hay festivos en ${state.year}.',
                )
              else
                for (final h in holidays) _row(context, state, h),
            ],
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, HolidaysState state, Holiday h) {
    final tag = h.source == 'custom'
        ? 'Cierre de la empresa'
        : (h.isWorkingDay ? 'Legal — trabajado' : 'Legal');
    final canRemove = h.source == 'custom' || h.isWorkingDay;
    final color = _holidayColor(h);
    final date = DateTime.parse(h.date);
    return ClayCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // Hoja de calendario: el día se encuentra de un vistazo.
              Container(
                width: 56,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(
                      '${date.day}',
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      _months[date.month - 1].toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          _holidayIcon(h),
                          size: 14,
                          color: AppColors.inkSecondary,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '${_weekdays[date.weekday - 1]} · $tag',
                            style: const TextStyle(
                              color: AppColors.inkSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (canEdit) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: canRemove
                  ? TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.signalRed,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _removeOverride(context, state, h),
                      icon: const Icon(Icons.undo, size: 18),
                      label: const Text('Quitar ajuste'),
                    )
                  : TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => _markWorking(context, state, h),
                      icon: const Icon(Icons.work_outline, size: 18),
                      label: const Text('Marcar laborable'),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Formulario de "Agregar día no laborable". Devuelve (fecha yyyy-MM-dd, nombre).
class _ClosureSheet extends StatefulWidget {
  const _ClosureSheet();

  @override
  State<_ClosureSheet> createState() => _ClosureSheetState();
}

class _ClosureSheetState extends State<_ClosureSheet> {
  final _nameController = TextEditingController();
  DateTime? _date;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    final date = _date;
    final name = _nameController.text.trim();
    final missing = [if (date == null) 'fecha', if (name.isEmpty) 'nombre'];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Agregar día no laborable',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _pickDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Fecha *',
                    suffixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(
                    date == null
                        ? 'Selecciona una fecha'
                        : '${_formatDate(_isoDate(date))} ${date.year}',
                    style: date == null
                        ? const TextStyle(color: AppColors.inkSecondary)
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  hintText: 'Ej. Cierre de fin de año',
                ),
              ),
              if (missing.isNotEmpty) ...[
                Text(
                  'Falta: ${missing.join(' y ')}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.inkSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 6),
              ],
              SizedBox(
                height: 52,
                child: FilledButton(
                  onPressed: missing.isEmpty
                      ? () => Navigator.of(context).pop((_isoDate(date!), name))
                      : null,
                  child: const Text(
                    'Guardar',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
