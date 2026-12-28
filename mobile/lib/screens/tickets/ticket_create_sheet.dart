import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/asset.dart';
import '../../models/client.dart';
import '../../models/client_location.dart';
import '../../models/role_names.dart';
import '../../models/service_ticket.dart';
import '../../models/status_labels.dart';
import '../../services/api_client.dart';
import '../../services/asset_api.dart';
import '../../services/client_api.dart';
import '../../services/client_location_api.dart';
import '../../services/ticket_api.dart';
import '../../state/auth_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/clay_choice_chip.dart';
import '../../widgets/detail_kit.dart';
import '../../widgets/required_parts_editor.dart';
import '../common/placeholder_screen.dart';

/// Formulario de creación de ticket. El Cliente reporta sobre su propia sede y puede filtrar los equipos por área
/// (espejo de ClientTicketDialog.vue). El personal (Administrador/Coordinador) elige cliente → sede → equipo y las
/// piezas obligatorias (espejo de TicketsListView.vue), y puede crear el cliente sin salir del flujo. En ambos casos el
/// área del equipo se ve al elegirlo y en el resumen. Opaco/clay a propósito: es un formulario de datos reales.
class TicketCreateSheet extends StatefulWidget {
  const TicketCreateSheet({super.key});

  static Future<bool?> show(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Sin arrastre para cerrar: un gesto al desplazar el formulario no debe borrar lo escrito.
      enableDrag: false,
      clipBehavior: Clip.antiAlias,
      backgroundColor: AppColors.canvasBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const TicketCreateSheet(),
    );
  }

  @override
  State<TicketCreateSheet> createState() => _TicketCreateSheetState();
}

class _TicketCreateSheetState extends State<TicketCreateSheet> {
  static const _priorities = ['Baja', 'Media', 'Alta', 'Critica'];

  final _descriptionController = TextEditingController();
  bool _loadingOptions = true;
  bool _submitting = false;
  String? _loadError;
  String? _submitError;
  bool _isStaff = false;

  List<Client> _clients = []; // Solo personal.
  String? _selectedClientId;

  List<ClientLocation> _locations = [];
  bool _loadingLocations = false;
  String? _locationsError;
  String? _selectedLocationId;

  List<Asset> _assets = []; // Equipos de la sede elegida.
  bool _loadingAssets = false;
  String? _assetsError;
  String? _selectedArea; // Solo Cliente.
  String? _selectedAssetId;

  String _priority = 'Media';
  List<RequiredPart> _requiredParts = [];

  Client? get _client =>
      _clients.where((c) => c.id == _selectedClientId).firstOrNull;

  ClientLocation? get _location =>
      _locations.where((l) => l.id == _selectedLocationId).firstOrNull;

  Asset? get _asset =>
      _assets.where((a) => a.id == _selectedAssetId).firstOrNull;

  /// Un cliente externo (sin contrato) no tiene equipos catalogados.
  bool get _showAssetPicker => !_isStaff || (_client?.isContractClient ?? true);

  List<String> get _areas => ({
    for (final a in _assets)
      if (a.area != null && a.area!.isNotEmpty) a.area!,
  }.toList())..sort();

  List<Asset> get _assetsInArea => _selectedArea == null
      ? _assets
      : _assets.where((a) => a.area == _selectedArea).toList();

  List<String> get _missing => [
    if (_isStaff && _selectedClientId == null) 'cliente',
    if (_selectedLocationId == null) 'sede',
    if (_descriptionController.text.trim().isEmpty) 'descripción',
  ];

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  String _errorText(Object e, String fallback) =>
      e is ApiException ? e.message : fallback;

  Future<void> _loadOptions() async {
    final auth = context.read<AuthState>();
    final clientId = auth.currentUser?.clientId;
    _isStaff = auth.hasAnyRole(RoleNames.staffRoles);
    setState(() {
      _loadingOptions = true;
      _loadError = null;
    });

    if (clientId == null && !_isStaff) {
      setState(() {
        _loadingOptions = false;
        _loadError = 'Tu usuario no tiene un cliente asociado.';
      });
      return;
    }

    try {
      if (clientId != null) {
        final locations = await ClientLocationApi(ApiClient.instance)
            .listForClient(clientId);
        if (!mounted) return;
        setState(() {
          _locations = locations;
          _loadingOptions = false;
        });
      } else {
        final clients = await ClientApi(ApiClient.instance).list();
        if (!mounted) return;
        setState(() {
          _clients = clients;
          _loadingOptions = false;
        });
      }
    } catch (e, st) {
      debugPrint('TicketCreateSheet._loadOptions failed: $e\n$st');
      if (!mounted) return;
      setState(() {
        _loadingOptions = false;
        _loadError = _errorText(
          e,
          _isStaff
              ? 'No se pudieron cargar los clientes.'
              : 'No se pudieron cargar tus sedes.',
        );
      });
    }
  }

  void _clearAssets() {
    _assets = [];
    _loadingAssets = false;
    _assetsError = null;
    _selectedArea = null;
    _selectedAssetId = null;
  }

  Future<void> _selectClient(String clientId) async {
    setState(() {
      _selectedClientId = clientId;
      _selectedLocationId = null;
      _locations = [];
      _clearAssets();
    });
    await _loadLocations(clientId);
  }

  Future<void> _loadLocations(String clientId) async {
    setState(() {
      _loadingLocations = true;
      _locationsError = null;
    });
    try {
      final locations = await ClientLocationApi(ApiClient.instance)
          .listForClient(clientId);
      if (!mounted || _selectedClientId != clientId) return;
      setState(() {
        _locations = locations;
        _loadingLocations = false;
      });
    } catch (e, st) {
      debugPrint('TicketCreateSheet._loadLocations failed: $e\n$st');
      if (!mounted || _selectedClientId != clientId) return;
      setState(() {
        _loadingLocations = false;
        _locationsError = _errorText(e, 'No se pudieron cargar las sedes.');
      });
    }
  }

  Future<void> _selectLocation(String locationId) async {
    setState(() {
      _selectedLocationId = locationId;
      _clearAssets();
    });
    await _loadAssets(locationId);
  }

  Future<void> _loadAssets(String locationId) async {
    setState(() {
      _loadingAssets = true;
      _assetsError = null;
    });
    try {
      final assets = await AssetApi(ApiClient.instance)
          .listByLocation(locationId);
      if (!mounted || _selectedLocationId != locationId) return;
      setState(() {
        _assets = assets;
        _loadingAssets = false;
      });
    } catch (e, st) {
      debugPrint('TicketCreateSheet._loadAssets failed: $e\n$st');
      if (!mounted || _selectedLocationId != locationId) return;
      setState(() {
        _loadingAssets = false;
        _assetsError = _errorText(e, 'No se pudieron cargar los equipos.');
      });
    }
  }

  Future<void> _createClient() async {
    final created = await context.push<Client>('/clients/new');
    if (created != null && mounted) {
      setState(() => _clients = [..._clients, created]);
      await _selectClient(created.id);
    }
  }

  Future<void> _pickClient() async {
    final picked = await _PickerSheet.show(
      context,
      title: 'Elegir cliente',
      searchHint: 'Buscar por nombre, NIT o ciudad',
      selected: _selectedClientId,
      options: [
        for (final c in _clients)
          _PickerOption(
            value: c.id,
            title: c.name,
            subtitle: c.cityNames.join(', '),
            keywords: c.taxId,
          ),
      ],
    );
    final id = picked?.value;
    if (id != null && id != _selectedClientId && mounted) {
      await _selectClient(id);
    }
  }

  Future<void> _pickLocation() async {
    final picked = await _PickerSheet.show(
      context,
      title: 'Elegir sede',
      searchHint: 'Buscar por nombre, ciudad o dirección',
      selected: _selectedLocationId,
      options: [
        for (final l in _locations)
          _PickerOption(
            value: l.id,
            title: l.name,
            subtitle: '${l.cityName} · ${l.address}',
          ),
      ],
    );
    final id = picked?.value;
    if (id != null && id != _selectedLocationId && mounted) {
      await _selectLocation(id);
    }
  }

  Future<void> _pickAsset() async {
    final picked = await _PickerSheet.show(
      context,
      title: 'Elegir equipo',
      searchHint: 'Buscar por modelo, serie o área',
      selected: _selectedAssetId,
      options: [
        const _PickerOption(
          value: null,
          title: 'Equipo no catalogado / otro',
          subtitle: 'Descríbelo en el problema',
        ),
        for (final a in _assetsInArea)
          _PickerOption(
            value: a.id,
            title: '${a.assetBrandName} ${a.model}',
            subtitle: 'Serie ${a.serialNumber}',
            badge: _areaLabel(a),
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() => _selectedAssetId = picked.value);
    }
  }

  static String _areaLabel(Asset a) =>
      a.area == null || a.area!.isEmpty ? 'Sin área' : 'Área: ${a.area}';

  Future<void> _submit() async {
    if (_missing.isNotEmpty || _submitting) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final created = await TicketApi(ApiClient.instance).create(
        clientLocationId: _selectedLocationId!,
        assetId: _showAssetPicker ? _selectedAssetId : null,
        description: _descriptionController.text.trim(),
        priority: _priority,
        requiredParts: _isStaff ? _requiredParts : const [],
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      // El inicio del Cliente muestra su propio aviso; el personal necesita saber quién quedó asignado.
      if (_isStaff) {
        messenger.showSnackBar(
          appSnackBar(
            created.technicianName != null
                ? 'Ticket creado y asignado a ${created.technicianName}.'
                : 'Ticket creado. No hay técnicos disponibles en la zona, quedó sin asignar.',
            type: AppMessageType.success,
          ),
        );
      }
    } catch (e, st) {
      debugPrint('TicketCreateSheet._submit failed: $e\n$st');
      if (!mounted) return;
      // En el pie de la hoja: un aviso flotante quedaría tapado por ella.
      setState(() {
        _submitting = false;
        _submitError = _errorText(e, 'No se pudo reportar el ticket.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loadingOptions && _loadError == null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            _header(context),
            Expanded(
              child: _loadingOptions
                  ? const Center(child: CircularProgressIndicator())
                  : _loadError != null
                  ? Column(
                      children: [
                        Expanded(child: PlaceholderScreen.error(_loadError!)),
                        TextButton.icon(
                          onPressed: _loadOptions,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    )
                  : _form(),
            ),
            if (ready) _footer(),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
    child: Row(
      children: [
        const Icon(
          Icons.confirmation_number_outlined,
          color: AppColors.signalBlue,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Reportar ticket',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          tooltip: 'Cerrar',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );

  Widget _form() {
    final asset = _asset;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSection(
            icon: Icons.place_outlined,
            title: '¿Dónde es?',
            fields: [
              if (_isStaff) ...[
                _PickerField(
                  label: 'Cliente *',
                  value: _client?.name,
                  hint: 'Selecciona un cliente',
                  onTap: _pickClient,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _createClient,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Crear cliente'),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              _PickerField(
                label: 'Sede *',
                value: _location == null
                    ? null
                    : '${_location!.name} — ${_location!.cityName}',
                hint: _isStaff && _selectedClientId == null
                    ? 'Primero elige el cliente'
                    : 'Selecciona una sede',
                loading: _loadingLocations,
                onTap:
                    _loadingLocations || (_isStaff && _selectedClientId == null)
                    ? null
                    : _pickLocation,
              ),
              if (_locationsError != null)
                _RetryNote(
                  text: _locationsError!,
                  onRetry: () => _loadLocations(_selectedClientId!),
                ),
            ],
          ),
          if (_showAssetPicker)
            FormSection(
              icon: Icons.print_outlined,
              title: 'Equipo (opcional)',
              fields: [
                if (!_isStaff && _areas.isNotEmpty) ...[
                  const Text(
                    'Área',
                    style: TextStyle(color: AppColors.inkSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final area in [null, ..._areas])
                        ClayChoiceChip(
                          label: Text(area ?? 'Todas las áreas'),
                          selected: _selectedArea == area,
                          onSelected: (_) => setState(() {
                            _selectedArea = area;
                            _selectedAssetId = null;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                _PickerField(
                  label: 'Equipo',
                  value: asset == null
                      ? null
                      : '${asset.assetBrandName} ${asset.model}',
                  hint: _selectedLocationId == null
                      ? 'Primero elige la sede'
                      : 'Equipo no catalogado / otro',
                  loading: _loadingAssets,
                  onTap: _selectedLocationId == null || _loadingAssets
                      ? null
                      : _pickAsset,
                ),
                if (_assetsError != null)
                  _RetryNote(
                    text: _assetsError!,
                    onRetry: () => _loadAssets(_selectedLocationId!),
                  )
                else if (_selectedLocationId != null &&
                    !_loadingAssets &&
                    _assets.isEmpty) ...[
                  const SizedBox(height: 10),
                  const NoteBox(
                    text: 'Esta sede no tiene equipos registrados.',
                  ),
                ],
                if (asset != null) ...[
                  const SizedBox(height: 10),
                  FactRow(
                    icon: Icons.meeting_room_outlined,
                    label: 'Área',
                    value: asset.area == null || asset.area!.isEmpty
                        ? 'Sin área'
                        : asset.area!,
                  ),
                  FactRow(
                    icon: Icons.tag,
                    label: 'Número de serie',
                    value: asset.serialNumber,
                  ),
                ],
              ],
            ),
          FormSection(
            icon: Icons.report_problem_outlined,
            title: 'El problema',
            fields: [
              TextField(
                controller: _descriptionController,
                minLines: 3,
                maxLines: 6,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                // Deja sitio bajo el campo para que el teclado no tape el contador.
                scrollPadding: const EdgeInsets.all(60),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Descripción del problema *',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Prioridad',
                style: TextStyle(color: AppColors.inkSecondary),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in _priorities)
                    ClayChoiceChip(
                      label: Text(StatusLabels.priority[p] ?? p),
                      selected: _priority == p,
                      onSelected: (_) => setState(() => _priority = p),
                    ),
                ],
              ),
            ],
          ),
          if (_isStaff)
            FormSection(
              icon: Icons.build_outlined,
              title: 'Piezas obligatorias (opcional)',
              fields: [
                RequiredPartsEditor(
                  parts: _requiredParts,
                  assetId: _selectedAssetId,
                  clientLocationId: _selectedLocationId,
                  onChanged: (v) => setState(() => _requiredParts = v),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _footer() {
    final missing = _missing;
    return Container(
      color: AppColors.claySurface,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_submitError != null) ...[
            NoteBox(
              text: _submitError!,
              icon: Icons.error_outline,
              color: AppColors.signalRed,
            ),
            const SizedBox(height: 8),
          ] else if (missing.isNotEmpty) ...[
            Text(
              'Falta: ${missing.join(', ')}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.inkSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
          ],
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: missing.isEmpty && !_submitting ? _submit : null,
              child: _submitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(
                      'Reportar',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Campo que abre una lista con buscador, en vez de un desplegable donde no se puede buscar.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.hint,
    required this.onTap,
    this.loading = false,
  });

  final String label;
  final String? value;
  final String hint;
  final bool loading;

  /// Null = deshabilitado.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          enabled: onTap != null,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          suffixIcon: loading
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : const Icon(Icons.expand_more),
        ),
        child: Text(
          loading ? 'Cargando…' : (value ?? hint),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: value == null
              ? const TextStyle(color: AppColors.inkSecondary)
              : null,
        ),
      ),
    );
  }
}

class _RetryNote extends StatelessWidget {
  const _RetryNote({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        NoteBox(
          text: text,
          icon: Icons.error_outline,
          color: AppColors.signalRed,
        ),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Reintentar'),
        ),
      ],
    ),
  );
}

class _PickerOption {
  const _PickerOption({
    required this.value,
    required this.title,
    this.subtitle = '',
    this.badge,
    this.keywords,
  });

  /// Null = la opción "ninguno".
  final String? value;
  final String title;
  final String subtitle;

  /// Dato destacado de la opción (el área del equipo).
  final String? badge;
  final String? keywords;

  bool matches(String query) =>
      '$title $subtitle ${badge ?? ''} ${keywords ?? ''}'
          .toLowerCase()
          .contains(query);
}

/// Devuelve la opción elegida, o null si se cerró sin elegir.
class _PickerSheet extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.searchHint,
    required this.options,
    required this.selected,
  });

  final String title;
  final String searchHint;
  final List<_PickerOption> options;
  final String? selected;

  static Future<_PickerOption?> show(
    BuildContext context, {
    required String title,
    required String searchHint,
    required List<_PickerOption> options,
    required String? selected,
  }) {
    FocusScope.of(context).unfocus();
    return showModalBottomSheet<_PickerOption>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: AppColors.claySurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PickerSheet(
        title: title,
        searchHint: searchHint,
        options: options,
        selected: selected,
      ),
    );
  }

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final options = _query.isEmpty
        ? widget.options
        : widget.options.where((o) => o.matches(_query)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.9,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  onChanged: (v) =>
                      setState(() => _query = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: widget.searchHint,
                    prefixIcon: const Icon(Icons.search),
                  ),
                ),
              ),
              Expanded(
                child: options.isEmpty
                    ? const SingleChildScrollView(
                        padding: EdgeInsets.all(16),
                        child: EmptyHint(
                          icon: Icons.search_off,
                          text: 'Nada coincide con la búsqueda.',
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: options.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) => _tile(options[index]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(_PickerOption option) {
    final selected = option.value != null && option.value == widget.selected;
    return ListTile(
      minVerticalPadding: 12,
      selected: selected,
      onTap: () => Navigator.of(context).pop(option),
      trailing: selected ? const Icon(Icons.check_circle) : null,
      title: Text(
        option.title,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: option.subtitle.isEmpty && option.badge == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (option.subtitle.isNotEmpty) Text(option.subtitle),
                if (option.badge != null)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.signalBlueWash,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      option.badge!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
