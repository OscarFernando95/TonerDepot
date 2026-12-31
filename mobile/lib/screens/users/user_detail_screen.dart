import 'package:flutter/material.dart';

import '../../widgets/screen_title.dart';

import '../../widgets/detail_kit.dart';

import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/city.dart';
import '../../models/client_location_access.dart';
import '../../models/managed_user.dart';
import '../../models/role_names.dart';
import '../../services/api_client.dart';
import '../../services/city_api.dart';
import '../../state/auth_state.dart';
import '../../state/user_detail_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/phone_input.dart';
import '../../widgets/client_location_access_picker.dart';
import '../../widgets/department_city_picker.dart';
import '../../widgets/status_chip.dart';
import '../../widgets/app_feedback.dart';

// Espejo de _roleIcon en users_list_screen.dart.
IconData _roleIcon(String roleName) {
  switch (roleName) {
    case RoleNames.administrador:
      return Icons.admin_panel_settings_outlined;
    case RoleNames.coordinador:
      return Icons.supervisor_account_outlined;
    case RoleNames.tecnico:
      return Icons.engineering_outlined;
    case RoleNames.cliente:
      return Icons.storefront_outlined;
    case RoleNames.ventas:
      return Icons.point_of_sale_outlined;
    default:
      return Icons.person_outline;
  }
}

class UserDetailScreen extends StatelessWidget {
  const UserDetailScreen({super.key, required this.user});

  final ManagedUser user;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) {
        final state = UserDetailState(ApiClient.instance, user);
        // Los nombres de sedes solo hacen falta si hay restricción que mostrar.
        if (user.roleName == RoleNames.cliente && user.restrictedToLocations) {
          state.loadLocationNames();
        }
        return state;
      },
      child: Scaffold(
        appBar: AppBar(
          title: const ScreenTitle(
            icon: Icons.person_outline,
            title: 'Usuario',
            subtitle: 'Cuenta y permisos',
          ),
        ),
        body: const _UserDetailBody(),
      ),
    );
  }
}

class _UserDetailBody extends StatelessWidget {
  const _UserDetailBody();

  Future<void> _showEditDialog(
    BuildContext context,
    UserDetailState state,
  ) async {
    final user = state.user;
    final cedulaController = TextEditingController(text: user.cedula);
    final fullNameController = TextEditingController(text: user.fullName);
    final emailController = TextEditingController(text: user.email ?? '');
    final phoneController = TextEditingController(text: user.phone ?? '');
    final addressController = TextEditingController(text: user.address ?? '');
    String? cityId = user.cityId;
    // Cascada Departamento→Ciudad: se deriva de la ciudad actual del
    // usuario una vez carguen los municipios (mismo patrón que
    // UsersView.vue al abrir el diálogo de edición).
    String? departmentName;
    List<City> cities = [];
    bool loading = true;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          if (loading) {
            CityApi(ApiClient.instance).list().then((loaded) {
              cities = loaded;
              departmentName = cities
                  .where((c) => c.id == cityId)
                  .map((c) => c.stateOrProvince)
                  .firstOrNull;
              setDialogState(() => loading = false);
            });
            return const AlertDialog(
              content: SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              ),
            );
          }
          bool isValid() =>
              cedulaController.text.trim().isNotEmpty &&
              fullNameController.text.trim().isNotEmpty &&
              isValidPhone(phoneController.text, required: true) &&
              addressController.text.trim().isNotEmpty &&
              cityId != null;
          return AlertDialog(
            title: const Text('Editar usuario'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: cedulaController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(labelText: 'Cédula *'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: fullNameController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Nombre completo *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailController,
                      decoration: const InputDecoration(labelText: 'Correo'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      inputFormatters: phoneInputFormatters,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Teléfono *',
                        errorText: phoneErrorText(phoneController.text),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: addressController,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Dirección *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DepartmentCityPicker(
                      cities: cities,
                      initialDepartmentName: departmentName,
                      initialCityId: cityId,
                      onChanged: (newDepartment, newCityId) =>
                          setDialogState(() {
                            departmentName = newDepartment;
                            cityId = newCityId;
                          }),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: isValid()
                    ? () async {
                        Navigator.of(dialogContext).pop();
                        final error = await state.updateUser(
                          cedula: cedulaController.text.trim(),
                          email: emailController.text.trim().isEmpty
                              ? null
                              : emailController.text.trim(),
                          fullName: fullNameController.text.trim(),
                          phone: phoneController.text.trim(),
                          address: addressController.text.trim(),
                          cityId: cityId!,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            appResultSnackBar(error, 'Usuario actualizado.'),
                          );
                        }
                      }
                    : null,
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Hoja con el mismo control que al crear el usuario, precargado con las
  /// sedes actuales. Al guardar llama a PUT /users/{id}/client-locations.
  Future<void> _showLocationAccessSheet(
    BuildContext context,
    UserDetailState state,
  ) async {
    final initial = ClientLocationAccess.fromUser(state.user);
    var access = initial;
    final result = await showModalBottomSheet<ClientLocationAccess>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            16 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cambiar sedes de acceso',
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Surte efecto de inmediato en lo que este usuario puede ver y reportar.',
                  style: TextStyle(color: AppColors.inkSecondary, fontSize: 12),
                ),
                const SizedBox(height: 16),
                ClientLocationAccessPicker(
                  clientId: state.user.clientId!,
                  value: access,
                  onChanged: (next) => setSheetState(() => access = next),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: access.isValid && !access.sameAs(initial)
                            ? () => Navigator.of(sheetContext).pop(access)
                            : null,
                        child: const Text('Guardar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !context.mounted) return;
    final error = await state.setClientLocations(result.requestIds);
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(appResultSnackBar(error, 'Sedes de acceso actualizadas.'));
  }

  Future<void> _confirmResetPassword(
    BuildContext context,
    UserDetailState state,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Restablecer contraseña?'),
        content: const Text(
          'Se genera una contraseña nueva y se envía por correo. Esto cierra cualquier sesión activa de este usuario.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Restablecer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await state.resetPassword();
    if (!context.mounted) return;
    if (result.error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(appSnackBar(result.error!, type: AppMessageType.error));
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Contraseña restablecida'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ya se envió por correo, pero esta es la única vez que se muestra en pantalla:',
            ),
            const SizedBox(height: 12),
            SelectableText(
              result.password!,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ).merge(AppTextStyles.tabularNumber),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: result.password!));
              ScaffoldMessenger.of(dialogContext).showSnackBar(
                appSnackBar(
                  'Contraseña copiada.',
                  type: AppMessageType.success,
                ),
              );
            },
            child: const Text('Copiar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Listo'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRevokeSessions(
    BuildContext context,
    UserDetailState state,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cerrar sesiones activas?'),
        content: const Text(
          'Se cierran todas las sesiones abiertas de este usuario (web y app). Tendrá que iniciar sesión de nuevo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cerrar sesiones'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final result = await state.revokeSessions();
    if (!context.mounted) return;
    final done = (result.revoked! > 0
        ? 'Se cerraron ${result.revoked} sesión(es).'
        : 'El usuario no tenía sesiones activas.');
    ScaffoldMessenger.of(context)
        .showSnackBar(appResultSnackBar(result.error, done));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<UserDetailState>();
    final auth = context.watch<AuthState>();
    final user = state.user;
    // El backend no protege contra auto-desactivación — lo hacemos acá para
    // que un Administrador no se bloquee a sí mismo por accidente.
    final isSelf = user.id == auth.currentUser?.id;

    final accessLabel = clientLocationAccessLabel(user, state.locationNames);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        HeroCard(
          icon: _roleIcon(user.roleName),
          title: user.fullName,
          subtitle: user.roleName,
          accent: user.isActive ? AppColors.signalBlue : AppColors.neutral,
          chips: [StatusChip.activeState(user.isActive)],
          body: [
            FactRow(
              icon: Icons.badge_outlined,
              label: 'Cédula',
              value: user.cedula,
            ),
            if (user.phone != null)
              FactRow(
                icon: Icons.phone_outlined,
                label: 'Teléfono',
                value: user.phone!,
              ),
            if (user.email != null)
              FactRow(
                icon: Icons.mail_outline,
                label: 'Correo',
                value: user.email!,
              ),
            if (user.address != null || user.cityName != null)
              FactRow(
                icon: Icons.place_outlined,
                label: user.cityName ?? 'Dirección',
                value: user.address ?? user.cityName!,
              ),
            if (accessLabel != null)
              FactRow(
                icon: Icons.storefront_outlined,
                label: 'Acceso a sedes',
                value: accessLabel,
              ),
            if (user.mustChangePassword) ...[
              const SizedBox(height: 8),
              const NoteBox(
                icon: Icons.key_outlined,
                color: AppColors.signalAmber,
                text: 'Pendiente de cambiar su contraseña inicial.',
              ),
            ],
          ],
          actions: [
            HeroAction(
              icon: Icons.edit_outlined,
              label: 'Editar',
              primary: true,
              onTap: state.busyWithAction
                  ? null
                  : () => _showEditDialog(context, state),
            ),
            if (user.roleName == RoleNames.cliente && user.clientId != null)
              HeroAction(
                icon: Icons.storefront_outlined,
                label: 'Sedes de acceso',
                onTap: state.busyWithAction
                    ? null
                    : () => _showLocationAccessSheet(context, state),
              ),
            HeroAction(
              icon: Icons.password_outlined,
              label: 'Restablecer contraseña',
              onTap: state.busyWithAction
                  ? null
                  : () => _confirmResetPassword(context, state),
            ),
            HeroAction(
              icon: Icons.logout,
              label: 'Cerrar sesiones',
              onTap: state.busyWithAction
                  ? null
                  : () => _confirmRevokeSessions(context, state),
            ),
            HeroAction(
              icon: user.isActive ? Icons.block : Icons.check_circle_outline,
              label: user.isActive ? 'Desactivar' : 'Activar',
              danger: user.isActive,
              onTap: state.busyWithAction || isSelf
                  ? null
                  : () async {
                      if (user.isActive &&
                          !await confirmDeactivation(
                            context,
                            title: '¿Desactivar usuario?',
                            message:
                                '${user.fullName} no podrá ingresar hasta que lo actives de nuevo.',
                          )) {
                        return;
                      }
                      final error = await state.setStatus(!user.isActive);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          appResultSnackBar(error, 'Estado actualizado.'),
                        );
                      }
                    },
            ),
          ],
        ),
        if (isSelf) ...[
          const SizedBox(height: 12),
          const NoteBox(
            text: 'No puedes desactivar tu propia cuenta desde acá.',
          ),
        ],
      ],
    );
  }
}
