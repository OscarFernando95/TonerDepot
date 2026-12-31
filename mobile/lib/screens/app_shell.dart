import 'package:flutter/material.dart';

import '../widgets/detail_kit.dart';
import '../widgets/shell_back_scope.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/role_names.dart';
import '../router/app_destinations.dart';
import '../services/api_client.dart';
import '../services/biometric_login_service.dart';
import '../services/inventory_api.dart';
import '../state/auth_state.dart';
import '../state/my_work_state.dart';
import '../state/part_requests_state.dart';
import '../theme/app_theme.dart';
import '../widgets/blinking_dot.dart';
import '../widgets/glass_panel.dart';
import '../widgets/app_feedback.dart';

/// Reemplaza a MainShell: ya no arma un IndexedStack fijo de 3 destinos —
/// `child` es lo que resuelve go_router (ver router/app_router.dart) para la
/// ruta activa, y el Drawer se arma filtrando kAppDestinations por el rol
/// del usuario (equivalente móvil de AppLayout.vue + meta.roles).
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

const _technicians = 'technicians';

class _AppShellState extends State<AppShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _bioAvailable = false;
  bool _bioEnabled = false;
  String _bioLabel = 'huella';
  // Solo staff: pedidos de repuestos abiertos (punto en "Técnicos" y tarjetas en esa pantalla).
  PartRequestsState? _partRequests;

  @override
  void dispose() {
    _partRequests?.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadBiometricState();
    // Tras un login manual, ofrece activar el ingreso con huella / Face ID.
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerBiometrics());
    // "Mi trabajo" es 100% self-service de Tecnico (technician_api.dart) —
    // llamarlo para otro rol solo produce errores 403 que nadie va a ver.
    final isTechnician = context.read<AuthState>().hasRole(RoleNames.tecnico);
    if (isTechnician) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<MyWorkState>().loadAll();
      });
    }
    if (context.read<AuthState>().hasAnyRole(RoleNames.staffRoles)) {
      _partRequests = PartRequestsState(InventoryApi(ApiClient.instance))
        ..load();
    }
  }

  Future<void> _loadBiometricState() async {
    final service = BiometricLoginService.instance;
    final available = await service.isAvailable();
    final enabled = available && await service.isEnabled();
    final label = available ? await service.methodLabel() : 'huella';
    if (!mounted) return;
    setState(() {
      _bioAvailable = available;
      _bioEnabled = enabled;
      _bioLabel = label;
    });
  }

  Future<void> _offerBiometrics() async {
    final offer = context.read<AuthState>().takeBiometricOffer();
    if (offer == null || !mounted) return;
    final service = BiometricLoginService.instance;
    final label = await service.methodLabel();
    if (!mounted) return;
    final accept = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          label == 'Face ID'
              ? '¿Ingresar con Face ID?'
              : '¿Ingresar con tu huella?',
        ),
        content: const Text(
          'La próxima vez entrarás sin escribir la contraseña. Se guarda cifrada solo en este dispositivo y puedes '
          'desactivarlo desde el menú.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Activar'),
          ),
        ],
      ),
    );
    if (accept == true) {
      final ok = await service.enable(offer.cedula, offer.password);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          ok
              ? 'Listo: la próxima vez puedes ingresar con ${label == 'Face ID' ? 'Face ID' : 'tu huella'}.'
              : 'No se activó el ingreso biométrico.',
          type: ok ? AppMessageType.success : AppMessageType.error,
        ),
      );
      await _loadBiometricState();
    } else {
      await service.markDeclined(offer.cedula);
    }
  }

  Future<void> _toggleBiometrics() async {
    final service = BiometricLoginService.instance;
    final cedula = context.read<AuthState>().currentUser?.cedula;
    Navigator.of(context).pop();
    if (_bioEnabled) {
      await service.disable();
      if (cedula != null) await service.markDeclined(cedula);
    } else if (cedula != null) {
      // Activarlo necesita la contraseña, que no guardamos: se ofrece de nuevo en el próximo ingreso con contraseña.
      await service.clearDeclined(cedula);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      appSnackBar(
        _bioEnabled ? 'Ingreso biométrico desactivado.' : 'Te lo ofreceremos la próxima vez que ingreses con tu contraseña.',
      ),
    );
    await _loadBiometricState();
  }

  void _selectDestination(AppDestination destination) {
    Navigator.of(context).pop();
    context.go(destination.path);
  }

  @override
  Widget build(BuildContext context) {
    final requests = _partRequests;
    if (requests == null) return _buildShell(context, hasRequests: false);
    return ChangeNotifierProvider<PartRequestsState>.value(
      value: requests,
      child: ListenableBuilder(
        listenable: requests,
        builder: (context, _) =>
            _buildShell(context, hasRequests: requests.requests.isNotEmpty),
      ),
    );
  }

  Widget _buildShell(BuildContext context, {required bool hasRequests}) {
    final auth = context.watch<AuthState>();
    final currentPath = GoRouterState.of(context).matchedLocation;
    final visibleDestinations = kAppDestinations
        .where((d) => auth.hasAnyRole(d.roles))
        .toList();
    // Barra inferior: solo los módulos fijados del rol (ver kBottomNavByRole); el resto está en el menú lateral.
    final pinnedNames = kBottomNavByRole[auth.currentUser?.role];
    final bottomDestinations = pinnedNames == null
        ? visibleDestinations
        : [
            for (final name in pinnedNames)
              ...visibleDestinations.where((d) => d.name == name),
          ];
    // Si "Técnicos" no está en la barra inferior, el aviso también va en el botón que abre el menú.
    final dotOnMenu =
        hasRequests && !bottomDestinations.any((d) => d.name == _technicians);
    AppDestination? current;
    for (final d in kAppDestinations) {
      if (d.path == currentPath) {
        current = d;
        break;
      }
    }

    return ShellBackScope(
      path: currentPath,
      homePath: '/dashboard',
      onNavigate: context.go,
      onBackIntercept: () {
        final scaffold = _scaffoldKey.currentState;
        if (scaffold == null || !scaffold.isDrawerOpen) return false;
        scaffold.closeDrawer();
        return true;
      },
      builder: (context, goBack) => _buildScaffold(
        context,
        auth: auth,
        title: current?.label ?? 'Toner',
        icon: current?.icon ?? Icons.home_outlined,
        goBack: goBack,
        dotOnMenu: dotOnMenu,
        hasRequests: hasRequests,
        currentPath: currentPath,
        visibleDestinations: visibleDestinations,
        bottomDestinations: bottomDestinations,
      ),
    );
  }

  Widget _buildScaffold(
    BuildContext context, {
    required AuthState auth,
    required String title,
    required IconData icon,
    required VoidCallback? goBack,
    required bool dotOnMenu,
    required bool hasRequests,
    required String currentPath,
    required List<AppDestination> visibleDestinations,
    required List<AppDestination> bottomDestinations,
  }) {
    final menuButton = dotOnMenu
        ? const Stack(
            alignment: Alignment.center,
            children: [
              DrawerButton(),
              Positioned(top: 12, right: 12, child: BlinkingDot()),
            ],
          )
        : const DrawerButton();
    return Scaffold(
      key: _scaffoldKey,
      // Necesario para que GlassAppBar tenga algo real detrás que difuminar
      // (ver _HeaderGlow) — sin esto, el blur no tiene efecto visible.
      extendBodyBehindAppBar: true,
      // El scrim gris oscuro por defecto (45% negro) se mezcla con el blur
      // del Drawer y lo deja con un aspecto sucio/turbio en vez de liviano —
      // con la pantalla ya clara detrás, basta un scrim mucho más sutil.
      drawerScrimColor: AppColors.inkPrimary.withValues(alpha: 0.12),
      appBar: GlassAppBar(
        title: title,
        icon: icon,
        leadingWidth: goBack == null ? null : 96,
        leading: goBack == null
            ? menuButton
            : Row(
                children: [
                  BackButton(onPressed: goBack),
                  menuButton,
                ],
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
            onPressed: () => auth.logout(),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: Colors.transparent,
        shape: const RoundedRectangleBorder(),
        // El Drawer sí tiene contenido real detrás (la pantalla, oscurecida
        // por el scrim) — a diferencia del AppBar, aquí el blur funciona sin
        // ningún fondo decorativo de por medio.
        child: GlassPanel(
          // MaterialType.transparency: no pinta color propio (el tinte ya lo
          // pone GlassPanel), pero sí le da a los ListTile de abajo un
          // Material real donde pintar el splash del tap — sin esto, Flutter
          // no puede pintar el ink splash sobre un Container transparente y
          // lo avisa en cada frame ("ink splashes may be invisible").
          child: Material(
            type: MaterialType.transparency,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: HeroCard(
                      icon: Icons.person_outline,
                      title: auth.currentUser?.fullName ?? 'TONER',
                      subtitle: auth.currentUser?.role,
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.neutralSoft),
                  // El encabezado queda fijo y los módulos se deslizan: un rol de staff tiene más módulos de los que
                  // caben en pantalla (y en pantallas bajas ni siquiera los de un técnico).
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        for (final destination in visibleDestinations)
                          _DrawerItem(
                            icon: destination.icon,
                            label: destination.label,
                            selected: destination.path == currentPath,
                            dot:
                                hasRequests && destination.name == _technicians,
                            onTap: () => _selectDestination(destination),
                          ),
                      ],
                    ),
                  ),
                  if (_bioAvailable) ...[
                    const Divider(height: 1, color: AppColors.neutralSoft),
                    _DrawerItem(
                      icon: _bioLabel == 'Face ID'
                          ? Icons.face_outlined
                          : Icons.fingerprint,
                      label: _bioEnabled
                          ? 'Desactivar ingreso con $_bioLabel'
                          : 'Activar ingreso con $_bioLabel',
                      selected: false,
                      onTap: _toggleBiometrics,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          const _HeaderGlow(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: kToolbarHeight),
              child: widget.child,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _GlassBottomNav(
        destinations: bottomDestinations,
        currentPath: currentPath,
        dotOn: hasRequests ? _technicians : null,
        onSelect: (d) => context.go(d.path),
      ),
    );
  }
}

/// Barra inferior fija con los módulos más usados del rol (hasta 5), repartidos en partes iguales. El resto de módulos
/// está en el menú lateral.
class _GlassBottomNav extends StatelessWidget {
  const _GlassBottomNav({
    required this.destinations,
    required this.currentPath,
    required this.onSelect,
    this.dotOn,
  });

  /// Nombre del destino que lleva el punto de aviso.
  final String? dotOn;
  final List<AppDestination> destinations;
  final String currentPath;
  final ValueChanged<AppDestination> onSelect;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (final d in destinations)
                Expanded(
                  child: _BottomNavItem(
                    icon: d.icon,
                    label: d.shortLabel ?? d.label,
                    selected: d.path == currentPath,
                    dot: d.name == dotOn,
                    onTap: () => onSelect(d),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dot = false,
  });

  final bool dot;

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? AppColors.signalBlueBright
        : AppColors.inkSecondary;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? AppColors.signalBlueWash : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, color: color, size: 24),
                  if (dot)
                    const Positioned(top: -2, right: -4, child: BlinkingDot()),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fondo decorativo detrás del GlassAppBar y del Drawer — sin esto,
/// `BackdropFilter` solo difumina el color plano de `canvasBg` (o, en
/// pantallas todavía vacías de las Fases C-F, directamente nada) y el
/// "glass" no se distingue de una barra sólida con opacidad. Dos manchas de
/// color en vez de una para que se note incluso si el contenido de abajo es
/// un placeholder en blanco. Ignora eventos de puntero: es puramente visual.
class _HeaderGlow extends StatelessWidget {
  const _HeaderGlow();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -140,
            right: -80,
            width: 300,
            height: 300,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [Color(0x662F6FED), Colors.transparent],
                ),
              ),
            ),
          ),
          Positioned(
            top: -100,
            left: -100,
            width: 260,
            height: 260,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [Color(0x55D9A441), Colors.transparent],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dot = false,
  });

  final bool dot;

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Material (no Container con color): el ListTile pinta su fondo y el splash sobre el Material más cercano.
    return Material(
      color: selected ? AppColors.signalBlueWash : Colors.transparent,
      child: ListTile(
        trailing: dot ? const BlinkingDot() : null,
        leading: Icon(
          icon,
          color: selected ? AppColors.signalBlueBright : AppColors.inkSecondary,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.inkPrimary : AppColors.inkSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
