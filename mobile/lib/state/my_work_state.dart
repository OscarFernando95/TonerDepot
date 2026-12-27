import 'package:flutter/foundation.dart';

import '../models/checkout_uploads.dart';
import '../models/maintenance_order.dart';
import '../models/my_work_filters.dart';
import '../models/pending_installation.dart';
import '../models/service_ticket.dart';
import '../models/technician_status.dart';

import 'package:image_picker/image_picker.dart';

import '../screens/signature_screen.dart';
import '../services/api_client.dart';
import '../services/device_capture.dart';
import '../services/inventory_api.dart';
import '../services/maintenance_order_api.dart';
import '../services/realtime_service.dart';
import '../services/technician_api.dart';
import '../services/ticket_api.dart';

/// Espejo de MyWorkView.vue, recortado al alcance de esta versión: tickets,
/// órdenes e instalaciones pendientes propias, con check-in/check-out.
/// Coverage (trabajo de otros técnicos) queda para una siguiente iteración.
class MyWorkState extends ChangeNotifier {
  MyWorkState(ApiClient client, {required bool Function() isTechnician})
    : _roleIsTechnician = isTechnician,
      _technicianApi = TechnicianApi(client),
      _ticketApi = TicketApi(client),
      _orderApi = MaintenanceOrderApi(client),
      inventoryApi = InventoryApi(client) {
    // Un ticket/orden asignado o quitado desde la web actualiza esta pantalla sola. No mientras hay una
    // acción de check-in/out en curso (busyWithAction): eso ya recarga todo al terminar.
    _unsubscribe = RealtimeService.instance.subscribe(
      [
        'Ticket',
        'MaintenanceOrder',
        'Visit',
        'Technician',
        'TechnicianAsset',
        'Asset',
        'Zone',
        'MeterReading',
      ],
      (_) {
        if (!busyWithAction) loadAll(silent: true);
      },
    );
  }

  final TechnicianApi _technicianApi;
  final TicketApi _ticketApi;
  final MaintenanceOrderApi _orderApi;

  // Este estado vive en la raíz de la app para TODOS los roles (ver main.dart — MyWorkState se crea una
  // sola vez, antes de saber quién inicia sesión), pero sus llamadas son exclusivas de Técnico. Sin este
  // chequeo, la suscripción en tiempo real de arriba (cualquier cambio de Ticket/MaintenanceOrder/etc.,
  // incluido uno que un Admin/Coordinador acabe de generar él mismo) disparaba loadAll() para cualquier
  // rol y el backend respondía 403 en los tres endpoints de Técnico. Se consulta el rol vigente en cada
  // llamada (viene de AuthState vía main.dart), así no depende de que alguien lo haya fijado antes.
  final bool Function() _roleIsTechnician;

  /// Kit y repuestos del check-out (la hoja los consulta directamente).
  final InventoryApi inventoryApi;
  late final VoidCallback _unsubscribe;

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  bool loading = false;
  bool busyWithAction = false;
  String? error;

  /// Avisos de stock negativo del último check-out exitoso (la visita ya está cerrada); vacío si no hubo.
  List<String> lastStockWarnings = [];

  TechnicianSelfStatus? status;
  List<ServiceTicket> tickets = [];
  List<MaintenanceOrder> orders = [];
  List<PendingInstallation> installations = [];

  /// Tickets pendientes de las máquinas del técnico que NO son suyos (de otro técnico o sin asignar). Solo lectura.
  List<ServiceTicket> machineTickets = [];

  ServiceTicket? get activeTicket {
    final id = status?.activeServiceTicketId;
    if (id == null) return null;
    for (final t in tickets) {
      if (t.id == id) return t;
    }
    return null;
  }

  MaintenanceOrder? get activeOrder {
    final id = status?.activeMaintenanceOrderId;
    if (id == null) return null;
    for (final o in orders) {
      if (o.id == id) return o;
    }
    return null;
  }

  PendingInstallation? get activeInstallation {
    final id = status?.activeAssetInstallationId;
    if (id == null) return null;
    for (final i in installations) {
      if (i.assetId == id) return i;
    }
    return null;
  }

  bool get isBusy => status?.isBusy ?? false;

  List<ServiceTicket> get checkInableTickets => pendingTickets(tickets);

  List<MaintenanceOrder> get checkInableOrders => pendingOrders(orders);

  /// A diferencia de tickets/órdenes, una instalación "tomada por otro
  /// técnico" (takenByAnotherTechnician) sigue apareciendo en la lista — el
  /// backend la deja visible, solo bloquea el check-in (ver
  /// InstallationCard). No hay filtro de "checkInable" aquí porque eso lo
  /// decide cada tarjeta individualmente.
  List<PendingInstallation> get pendingInstallations => installations;

  Future<void> loadAll({bool silent = false}) async {
    if (!_roleIsTechnician()) return;
    if (!silent) {
      loading = true;
      error = null;
      notifyListeners();
    }
    try {
      final results = await Future.wait([
        _technicianApi.getMyStatus(),
        _ticketApi.listMine(),
        _orderApi.list(),
        _technicianApi.listPendingInstallations(),
        // Sección informativa: si falla no debe tumbar el resto de la pantalla.
        _loadMachineTickets(),
      ]);
      status = results[0] as TechnicianSelfStatus;
      tickets = results[1] as List<ServiceTicket>;
      orders = results[2] as List<MaintenanceOrder>;
      installations = results[3] as List<PendingInstallation>;
      final machine = results[4] as List<ServiceTicket>?;
      if (machine != null) machineTickets = machine;
    } catch (e, st) {
      debugPrint('MyWorkState.loadAll failed: $e\n$st');
      if (!silent) {
        error = e is ApiException ? e.message : 'No se pudo cargar tu trabajo.';
      }
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<List<ServiceTicket>?> _loadMachineTickets() async {
    try {
      return await _technicianApi.listMachineTickets();
    } catch (e, st) {
      debugPrint('MyWorkState._loadMachineTickets failed: $e\n$st');
      return null; // conserva lo que había
    }
  }

  /// Tickets y órdenes exigen la foto "antes" (ya tomada por quien llama). Se sube primero, y su id viaja en el
  /// check-in junto con la ubicación (se registra y se alerta si falta o está lejos; nunca bloquea).
  /// `photo` es null solo en un ticket reabierto: ya tiene las fotos de la primera visita.
  Future<String?> checkInTicket(ServiceTicket ticket, XFile? photo) =>
      _runAction(() async {
        String? evidenceId;
        PositionFix? position;
        if (photo == null) {
          position = await DeviceCapture.currentPosition();
        } else {
          (evidenceId, position) = await _uploadAndLocate(
            photo,
            'Antes',
            ticketId: ticket.id,
          );
        }
        return _technicianApi.checkIn(
          CheckInRequest(
            serviceTicketId: ticket.id,
            beforeEvidenceId: evidenceId,
            position: position,
          ),
        );
      });

  Future<String?> checkInOrder(MaintenanceOrder order, XFile photo) =>
      _runAction(() async {
        final (evidenceId, position) = await _uploadAndLocate(
          photo,
          'Antes',
          orderId: order.id,
        );
        return _technicianApi.checkIn(
          CheckInRequest(
            maintenanceOrderId: order.id,
            beforeEvidenceId: evidenceId,
            position: position,
          ),
        );
      });

  /// Las instalaciones no llevan foto (no hay ticket/orden al que atarla), pero sí ubicación.
  Future<String?> checkInInstallation(PendingInstallation installation) =>
      _runAction(() async {
        final position = await DeviceCapture.currentPosition();
        return _technicianApi.checkIn(
          CheckInRequest(assetId: installation.assetId, position: position),
        );
      });

  /// `photo` es la foto "después": obligatoria al resolver un ticket u orden (la hoja de check-out lo exige).
  Future<String?> checkOut(
    CheckOutRequest request, {
    XFile? photo,
    XFile? counterPhoto,
    SignatureResult? signature,
    CheckoutUploads? uploads,
  }) => _runAction(() async {
    // Si ya se subió en un intento anterior de esta misma hoja, se reutiliza (las fotos solo cuentan al cerrar la visita).
    final done = uploads ?? CheckoutUploads();
    if (signature != null) {
      if (identical(done.signature, signature) && done.signatureId != null) {
        request.signatureEvidenceId = done.signatureId;
      } else {
        final installation = activeInstallation;
        final onVisit = installation == null;
        request.signatureEvidenceId = await _technicianApi.uploadSignature(
          signature.png,
          signerName: signature.signerName,
          signerRole: signature.signerRole,
          ticketId: onVisit ? activeTicket?.id : null,
          orderId: onVisit && activeTicket == null ? activeOrder?.id : null,
          assetId: installation?.assetId,
        );
        done
          ..signature = signature
          ..signatureId = request.signatureEvidenceId;
      }
    }
    if (counterPhoto != null) {
      if (identical(done.counterFile, counterPhoto) && done.counterId != null) {
        request.counterEvidenceId = done.counterId;
      } else {
        // En una instalación no hay ticket/orden: la foto del contador cuelga del activo (como la firma).
        final installation = activeInstallation;
        final (evidenceId, _) = await _uploadAndLocate(
          counterPhoto,
          'Contador',
          ticketId: installation == null ? activeTicket?.id : null,
          orderId: installation == null && activeTicket == null
              ? activeOrder?.id
              : null,
          assetId: installation?.assetId,
        );
        request.counterEvidenceId = evidenceId;
        done
          ..counterFile = counterPhoto
          ..counterId = evidenceId;
      }
    }
    if (photo != null) {
      if (identical(done.afterFile, photo) && done.afterId != null) {
        request.afterEvidenceId = done.afterId;
        request.position =
            done.afterPosition ?? await DeviceCapture.currentPosition();
      } else {
        final (evidenceId, position) = await _uploadAndLocate(
          photo,
          'Despues',
          ticketId: activeTicket?.id,
          orderId: activeTicket == null ? activeOrder?.id : null,
        );
        request.afterEvidenceId = evidenceId;
        request.position = position;
        done
          ..afterFile = photo
          ..afterId = evidenceId
          ..afterPosition = position;
      }
    } else {
      request.position = await DeviceCapture.currentPosition();
    }
    return _technicianApi.checkOut(request);
  });

  Future<(String, PositionFix?)> _uploadAndLocate(
    XFile photo,
    String kind, {
    String? ticketId,
    String? orderId,
    String? assetId,
  }) async {
    final results = await Future.wait<Object?>([
      _technicianApi.uploadEvidence(
        photo,
        kind: kind,
        ticketId: ticketId,
        orderId: orderId,
        assetId: assetId,
      ),
      DeviceCapture.currentPosition(),
    ]);
    return (results[0] as String, results[1] as PositionFix?);
  }

  /// Corre una acción de check-in/check-out, recarga todo al terminar (igual
  /// que loadAll() tras cada acción en MyWorkView.vue) y devuelve un mensaje
  /// de error para mostrar en un SnackBar, o null si salió bien.
  /// El técnico se arrepiente de un mantenimiento que inició él mismo y todavía no empezó. Devuelve null si salió
  /// bien, o un mensaje de error (por ejemplo, si ya hizo check-in).
  Future<String?> cancelStartedMaintenance(MaintenanceOrder order) async {
    busyWithAction = true;
    notifyListeners();
    try {
      await _technicianApi.cancelStartedMaintenance(order.id);
      await loadAll();
      return null;
    } catch (e, st) {
      debugPrint('MyWorkState.cancelStartedMaintenance failed: $e\n$st');
      return e is ApiException
          ? e.message
          : 'No se pudo cancelar el mantenimiento.';
    } finally {
      busyWithAction = false;
      notifyListeners();
    }
  }

  /// El técnico programa (o reprograma) cuándo hará un mantenimiento Asignado. [plannedAt] es la hora local
  /// elegida; viaja como ISO UTC. Devuelve null si salió bien o el mensaje del servidor (fecha pasada, orden ya
  /// iniciada…) para mostrarlo.
  Future<String?> scheduleOrder(
    MaintenanceOrder order,
    DateTime plannedAt,
  ) async {
    try {
      final updated = await _orderApi.schedule(order.id, plannedAt);
      orders = [for (final o in orders) o.id == updated.id ? updated : o];
      notifyListeners();
      return null;
    } catch (e, st) {
      debugPrint('MyWorkState.scheduleOrder failed: $e\n$st');
      return e is ApiException
          ? e.message
          : 'No se pudo programar el mantenimiento.';
    }
  }

  Future<String?> _runAction(
    Future<TechnicianSelfStatus> Function() action,
  ) async {
    busyWithAction = true;
    lastStockWarnings = [];
    notifyListeners();
    try {
      final result = await action();
      lastStockWarnings = result.stockWarnings;
      await loadAll();
      return null;
    } catch (e, st) {
      debugPrint('MyWorkState._runAction failed: $e\n$st');
      return e is ApiException ? e.message : 'No se pudo completar la acción.';
    } finally {
      // `finally` (no solo el `catch`) para que el botón de check-in/check-out se reactive también
      // cuando la acción SÍ sale bien — si no, queda deshabilitado hasta el próximo hot reload, que es
      // lo que recrea el estado desde cero y "lo arregla" de casualidad.
      busyWithAction = false;
      notifyListeners();
    }
  }
}
