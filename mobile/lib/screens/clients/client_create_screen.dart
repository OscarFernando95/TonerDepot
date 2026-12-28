import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:latlong2/latlong.dart';

import '../../models/city.dart';
import '../common/location_picker_screen.dart';
import '../../services/api_client.dart';
import '../../services/city_api.dart';
import '../../services/client_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/phone_input.dart';
import '../../widgets/clay_icon_badge.dart';
import '../../widgets/clay_surface.dart';
import '../../widgets/department_city_picker.dart';
import '../../widgets/app_feedback.dart';
import '../common/placeholder_screen.dart';

/// Crear cliente — el backend exige al menos una sede (locations no puede
/// venir vacío, ver CreateClientRequestValidator), por eso el form arranca
/// con una fila de sede y permite agregar más.
class ClientCreateScreen extends StatefulWidget {
  const ClientCreateScreen({super.key});

  @override
  State<ClientCreateScreen> createState() => _ClientCreateScreenState();
}

class _LocationDraft {
  final nameController = TextEditingController();
  final addressController = TextEditingController();
  final contactNameController = TextEditingController();
  final contactPhoneController = TextEditingController();

  /// Cascada Departamento→Ciudad: es local al formulario, nunca se manda al
  /// backend (mismo comentario que CreateClientDialog.vue/UsersView.vue).
  String? departmentName;
  String? cityId;
  double? latitude;
  double? longitude;

  void dispose() {
    nameController.dispose();
    addressController.dispose();
    contactNameController.dispose();
    contactPhoneController.dispose();
  }
}

class _ClientCreateScreenState extends State<ClientCreateScreen> {
  final _nameController = TextEditingController();
  final _taxIdController = TextEditingController();
  final _contactNameController = TextEditingController();
  final _contactEmailController = TextEditingController();
  final _contactPhoneController = TextEditingController();
  bool _isContractClient = true;
  String _supportCoverage = 'HorarioOficina';
  bool _submitting = false;
  bool _loadingCities = true;
  String? _loadError;
  List<City> _cities = [];
  final List<_LocationDraft> _locations = [_LocationDraft()];

  @override
  void initState() {
    super.initState();
    _loadCities();
  }

  Future<void> _loadCities() async {
    try {
      final cities = await CityApi(ApiClient.instance).list();
      setState(() {
        _cities = cities;
        _loadingCities = false;
      });
    } catch (e) {
      setState(() {
        _loadingCities = false;
        _loadError = e is ApiException
            ? e.message
            : 'No se pudieron cargar las ciudades.';
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _taxIdController.dispose();
    _contactNameController.dispose();
    _contactEmailController.dispose();
    _contactPhoneController.dispose();
    for (final loc in _locations) {
      loc.dispose();
    }
    super.dispose();
  }

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+$');

  /// Vacío es válido: el correo es opcional (el servidor valida el formato).
  String? get _emailError {
    final email = _contactEmailController.text.trim();
    return email.isEmpty || _emailPattern.hasMatch(email)
        ? null
        : 'Correo no válido';
  }

  static List<String> _locationMissing(_LocationDraft l) => [
    if (l.cityId == null) 'ciudad',
    if (l.nameController.text.trim().isEmpty) 'nombre',
    if (l.addressController.text.trim().isEmpty) 'dirección',
    if (!isValidPhone(l.contactPhoneController.text)) 'teléfono válido',
  ];

  /// Lo que falta para poder crear, en orden de pantalla.
  List<String> get _missing => [
    if (_nameController.text.trim().isEmpty) 'nombre del cliente',
    if (!isValidPhone(_contactPhoneController.text)) 'teléfono válido',
    if (_emailError != null) 'correo válido',
    for (var i = 0; i < _locations.length; i++)
      if (_locationMissing(_locations[i]).isNotEmpty)
        'sede ${i + 1}: ${_locationMissing(_locations[i]).join(', ')}',
  ];

  void _removeLocation(_LocationDraft draft) {
    setState(() => _locations.remove(draft));
    // Se libera después del frame: sus campos todavía están montados.
    WidgetsBinding.instance.addPostFrameCallback((_) => draft.dispose());
  }

  Future<void> _submit() async {
    if (_missing.isNotEmpty || _submitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      final created = await ClientApi(ApiClient.instance).create(
        name: _nameController.text.trim(),
        taxId: _taxIdController.text.trim().isEmpty
            ? null
            : _taxIdController.text.trim(),
        contactName: _contactNameController.text.trim().isEmpty
            ? null
            : _contactNameController.text.trim(),
        contactEmail: _contactEmailController.text.trim().isEmpty
            ? null
            : _contactEmailController.text.trim(),
        contactPhone: _contactPhoneController.text.trim().isEmpty
            ? null
            : _contactPhoneController.text.trim(),
        isContractClient: _isContractClient,
        supportCoverage: _supportCoverage,
        locations: [
          for (final loc in _locations)
            (
              cityId: loc.cityId!,
              name: loc.nameController.text.trim(),
              address: loc.addressController.text.trim(),
              contactName: loc.contactNameController.text.trim().isEmpty
                  ? null
                  : loc.contactNameController.text.trim(),
              contactPhone: loc.contactPhoneController.text.trim().isEmpty
                  ? null
                  : loc.contactPhoneController.text.trim(),
              latitude: loc.latitude,
              longitude: loc.longitude,
            ),
        ],
      );
      if (mounted) Navigator.of(context).pop(created);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            e is ApiException ? e.message : 'No se pudo crear el cliente.',
            type: AppMessageType.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loadingCities && _loadError == null;
    return Scaffold(
      appBar: AppBar(
        title: const ScreenTitle(
          icon: Icons.add_business_outlined,
          title: 'Nuevo cliente',
          subtitle: 'Datos y sedes',
        ),
      ),
      body: _loadingCities
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Column(
              children: [
                Expanded(child: PlaceholderScreen.error(_loadError!)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _loadingCities = true;
                        _loadError = null;
                      });
                      _loadCities();
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ),
              ],
            )
          : _form(),
      bottomNavigationBar: ready ? _footer(context) : null,
    );
  }

  Widget _form() {
    final name = _nameController.text.trim();
    // Columna y no ListView: las sedes fuera de pantalla no deben perder lo escrito.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroCard(
            icon: Icons.business_outlined,
            title: name.isEmpty ? 'Nuevo cliente' : name,
            subtitle:
                '${_isContractClient ? 'Con contrato' : 'Sin contrato'} · '
                '${_supportCoverage == 'Continuo24x7' ? 'Soporte 24/7' : 'Horario de oficina'} · '
                '${_locations.length} ${_locations.length == 1 ? 'sede' : 'sedes'}',
          ),
          const SizedBox(height: 14),
          FormSection(
            icon: Icons.badge_outlined,
            title: 'Identificación',
            fields: [
              TextField(
                controller: _nameController,
                maxLength: 200,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  prefixIcon: Icon(Icons.business_outlined),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _taxIdController,
                maxLength: 50,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'NIT (opcional)',
                  prefixIcon: Icon(Icons.numbers),
                  counterText: '',
                ),
              ),
            ],
          ),
          FormSection(
            icon: Icons.contact_phone_outlined,
            title: 'Contacto principal (opcional)',
            fields: [
              TextField(
                controller: _contactNameController,
                maxLength: 200,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nombre del contacto',
                  prefixIcon: Icon(Icons.person_outline),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _contactPhoneController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: phoneInputFormatters,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Teléfono',
                  prefixIcon: const Icon(Icons.phone_outlined),
                  errorText: phoneErrorText(_contactPhoneController.text),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _contactEmailController,
                maxLength: 256,
                keyboardType: TextInputType.emailAddress,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Correo',
                  prefixIcon: const Icon(Icons.mail_outline),
                  errorText: _emailError,
                  counterText: '',
                ),
              ),
            ],
          ),
          FormSection(
            icon: Icons.support_agent_outlined,
            title: 'Tipo de servicio',
            fields: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cliente con contrato'),
                subtitle: const Text(
                  'Apágalo si es un cliente externo sin equipos catalogados',
                  style: TextStyle(fontSize: 12),
                ),
                value: _isContractClient,
                onChanged: (v) => setState(() => _isContractClient = v),
              ),
              const SizedBox(height: 8),
              const Text(
                'Cobertura de soporte',
                style: TextStyle(color: AppColors.inkSecondary),
              ),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 'HorarioOficina',
                    icon: Icon(Icons.schedule),
                    label: Text('Oficina'),
                  ),
                  ButtonSegment(
                    value: 'Continuo24x7',
                    icon: Icon(Icons.all_inclusive),
                    label: Text('24/7'),
                  ),
                ],
                selected: {_supportCoverage},
                onSelectionChanged: (v) =>
                    setState(() => _supportCoverage = v.first),
              ),
            ],
          ),
          SectionHeader(
            icon: Icons.storefront_outlined,
            title: 'Sedes',
            count: _locations.length,
          ),
          for (var i = 0; i < _locations.length; i++)
            Padding(
              key: ObjectKey(_locations[i]),
              padding: const EdgeInsets.only(bottom: 12),
              child: _LocationForm(
                number: i + 1,
                complete: _locationMissing(_locations[i]).isEmpty,
                draft: _locations[i],
                cities: _cities,
                onChanged: () => setState(() {}),
                onRemove: _locations.length > 1
                    ? () => _removeLocation(_locations[i])
                    : null,
              ),
            ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => setState(() => _locations.add(_LocationDraft())),
            icon: const Icon(Icons.add_location_alt_outlined, size: 18),
            label: const Text('Agregar otra sede'),
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final missing = _missing;
    // El pie sube con el teclado para que "Crear cliente" no quede tapado.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: AppColors.claySurface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (missing.isNotEmpty) ...[
                  Text(
                    'Falta: ${missing.join(' · ')}',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
                            'Crear cliente',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LocationForm extends StatelessWidget {
  const _LocationForm({
    required this.number,
    required this.complete,
    required this.draft,
    required this.cities,
    required this.onChanged,
    this.onRemove,
  });

  final int number;
  final bool complete;
  final _LocationDraft draft;
  final List<City> cities;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  Future<void> _pickOnMap(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final lat = draft.latitude;
    final lon = draft.longitude;
    final picked = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => LocationPickerScreen(
          initial: lat != null && lon != null ? LatLng(lat, lon) : null,
          searchHint: draft.addressController.text.trim(),
        ),
      ),
    );
    if (picked == null) return;
    draft.latitude = picked.latitude;
    draft.longitude = picked.longitude;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final name = draft.nameController.text.trim();
    final hasPoint = draft.latitude != null && draft.longitude != null;
    return ClaySurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClayIconBadge(
                icon: complete
                    ? Icons.check_circle_outline
                    : Icons.storefront_outlined,
                color: complete ? AppColors.signalBlue : AppColors.signalAmber,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name.isEmpty ? 'Sede $number' : 'Sede $number · $name',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                  ),
                ),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: 'Quitar sede',
                  icon: const Icon(
                    Icons.delete_outline,
                    color: AppColors.signalRed,
                  ),
                  onPressed: onRemove,
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: draft.nameController,
            maxLength: 200,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: 'Nombre de la sede *',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          DepartmentCityPicker(
            cities: cities,
            initialDepartmentName: draft.departmentName,
            initialCityId: draft.cityId,
            onChanged: (departmentName, cityId) {
              draft.departmentName = departmentName;
              draft.cityId = cityId;
              onChanged();
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: draft.addressController,
            maxLength: 300,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: 'Dirección *',
              prefixIcon: Icon(Icons.place_outlined),
              counterText: '',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => _pickOnMap(context),
            icon: Icon(hasPoint ? Icons.edit_location_alt : Icons.map_outlined),
            label: Text(
              hasPoint
                  ? 'Cambiar punto en el mapa'
                  : 'Elegir ubicación en el mapa',
              textAlign: TextAlign.center,
            ),
          ),
          if (hasPoint) ...[
            const SizedBox(height: 8),
            NoteBox(
              icon: Icons.my_location,
              text:
                  'Ubicación marcada: ${draft.latitude!.toStringAsFixed(5)}, '
                  '${draft.longitude!.toStringAsFixed(5)}',
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Quién atiende en la sede (opcional)',
            style: TextStyle(color: AppColors.inkSecondary),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: draft.contactNameController,
            maxLength: 200,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Contacto',
              prefixIcon: Icon(Icons.person_outline),
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: draft.contactPhoneController,
            keyboardType: TextInputType.phone,
            inputFormatters: phoneInputFormatters,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              labelText: 'Teléfono',
              prefixIcon: const Icon(Icons.phone_outlined),
              errorText: phoneErrorText(draft.contactPhoneController.text),
            ),
          ),
        ],
      ),
    );
  }
}
