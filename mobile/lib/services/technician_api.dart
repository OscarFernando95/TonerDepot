import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../models/inventory.dart';
import '../models/maintenance_order.dart';
import '../models/maintenance_thread_text.dart';
import '../models/paged_result.dart';
import '../models/pending_installation.dart';
import '../models/service_ticket.dart';
import '../models/technician_status.dart';
import 'api_client.dart';
import 'device_capture.dart';

class CheckInRequest {
  final String? serviceTicketId;
  final String? maintenanceOrderId;
  final String? assetId;

  /// Ubicación del técnico y foto "antes" ya subida (obligatoria para tickets y órdenes).
  final PositionFix? position;
  final String? beforeEvidenceId;

  CheckInRequest({
    this.serviceTicketId,
    this.maintenanceOrderId,
    this.assetId,
    this.position,
    this.beforeEvidenceId,
  });

  Map<String, dynamic> toJson() => {
    if (serviceTicketId != null) 'serviceTicketId': serviceTicketId,
    if (maintenanceOrderId != null) 'maintenanceOrderId': maintenanceOrderId,
    if (assetId != null) 'assetId': assetId,
    if (position != null) ...{
      'latitude': position!.latitude,
      'longitude': position!.longitude,
      'accuracyMeters': position!.accuracyMeters,
    },
    if (beforeEvidenceId != null) 'beforeEvidenceId': beforeEvidenceId,
  };
}

/// Ver frontend-web/src/api/technicianSelf.ts (CheckOutRequest) para el
/// contrato completo. Cubre ticket, orden de mantenimiento e instalación de
/// activo — mismos campos condicionales que checkoutFormValid en
/// MyWorkView.vue (ver CheckoutSheet para el detalle de cuáles son
/// obligatorios en cada caso).
class CheckOutRequest {
  final bool resolved;
  final String? notes;
  final String? area;
  final int? initialCounterValue;
  final DateTime? initialCounterDate;
  final bool? generalMaintenanceDone;
  final bool? unitsMaintenanceDone;
  final int? existingConsumablesPrints;
  final String? externalAssetBrand;
  final String? externalAssetModel;
  final int? externalAssetCounter;

  /// Piezas usadas (kit marcado + repuestos). Solo tickets y órdenes: el servidor responde 409 en instalaciones.
  final List<UsedPart> parts;

  /// Ubicación al cerrar y foto "después" ya subida (obligatoria al resolver un ticket u orden).
  // No son final: MyWorkState los completa (ubicación y foto ya subida) justo antes de enviar.
  PositionFix? position;
  String? afterEvidenceId;

  /// Foto del contador ya subida: obligatoria al completar una orden (respalda la lectura).
  String? counterEvidenceId;

  /// Firma del cliente ya subida (kind 'Firma'): obligatoria al resolver un ticket u orden.
  String? signatureEvidenceId;

  CheckOutRequest({
    required this.resolved,
    this.notes,
    this.area,
    this.initialCounterValue,
    this.initialCounterDate,
    this.generalMaintenanceDone,
    this.unitsMaintenanceDone,
    this.existingConsumablesPrints,
    this.externalAssetBrand,
    this.externalAssetModel,
    this.externalAssetCounter,
    this.parts = const [],
    this.position,
    this.afterEvidenceId,
    this.counterEvidenceId,
    this.signatureEvidenceId,
  });

  Map<String, dynamic> toJson() => {
    'resolved': resolved,
    'notes': notes,
    'area': area,
    'initialCounterValue': initialCounterValue,
    'initialCounterDate': initialCounterDate?.toUtc().toIso8601String(),
    'generalMaintenanceDone': generalMaintenanceDone,
    'unitsMaintenanceDone': unitsMaintenanceDone,
    'existingConsumablesPrints': existingConsumablesPrints,
    'externalAssetBrand': externalAssetBrand,
    'externalAssetModel': externalAssetModel,
    'externalAssetCounter': externalAssetCounter,
    if (parts.isNotEmpty) 'parts': parts.map((p) => p.toJson()).toList(),
    if (position != null) ...{
      'latitude': position!.latitude,
      'longitude': position!.longitude,
      'accuracyMeters': position!.accuracyMeters,
    },
    if (afterEvidenceId != null) 'afterEvidenceId': afterEvidenceId,
    if (counterEvidenceId != null) 'counterEvidenceId': counterEvidenceId,
    if (signatureEvidenceId != null) 'signatureEvidenceId': signatureEvidenceId,
  };
}

class TechnicianApi {
  TechnicianApi(this._client);
  final ApiClient _client;

  Future<TechnicianSelfStatus> getMyStatus() async {
    try {
      final response = await _client.dio.get('/technicians/me/status');
      return TechnicianSelfStatus.fromJson(
        response.data as Map<String, dynamic>,
      );
    } catch (e, st) {
      debugPrint('TechnicianApi.getMyStatus failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  Future<List<PendingInstallation>> listPendingInstallations() async {
    try {
      final response = await _client.dio.get(
        '/technicians/me/pending-installations',
      );
      final page = PagedResult<PendingInstallation>.fromJson(
        response.data as Map<String, dynamic>,
        PendingInstallation.fromJson,
      );
      return page.items;
    } catch (e, st) {
      debugPrint('TechnicianApi.listPendingInstallations failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  /// Tickets pendientes (Abierto/SinAsignar/Asignado/EnProceso) de las máquinas vinculadas al técnico que NO
  /// están asignados a él (de otro técnico o sin asignar). Solo para consulta.
  Future<List<ServiceTicket>> listMachineTickets() async {
    try {
      final response = await _client.dio.get('/technicians/me/machine-tickets');
      final page = PagedResult<ServiceTicket>.fromJson(
        response.data as Map<String, dynamic>,
        ServiceTicket.fromJson,
      );
      return page.items;
    } catch (e, st) {
      debugPrint('TechnicianApi.listMachineTickets failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  /// Inicia por su cuenta un mantenimiento a demanda de un equipo de su zona (o vinculado a él): la orden nace
  /// asignada a él y se atiende con el check-in de siempre. El servidor valida alcance, horario y que el equipo
  /// no tenga ya una orden abierta. Con [plannedAt] (hora local; viaja en ISO UTC) la orden nace ya programada y el
  /// cliente ve la fecha.
  Future<MaintenanceOrder> startMaintenance({
    required String assetId,
    required bool includesGeneral,
    required bool includesUnits,
    required bool includesConsumables,
    String? reason,
    DateTime? plannedAt,
  }) async {
    try {
      final response = await _client.dio.post(
        '/technicians/me/maintenance-orders',
        data: startMaintenanceBody(
          assetId: assetId,
          includesGeneral: includesGeneral,
          includesUnits: includesUnits,
          includesConsumables: includesConsumables,
          reason: reason,
          plannedAt: plannedAt,
        ),
      );
      return MaintenanceOrder.fromJson(response.data as Map<String, dynamic>);
    } catch (e, st) {
      debugPrint('TechnicianApi.startMaintenance failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  /// Se arrepiente de un mantenimiento que inició él mismo y todavía no empezó (sin check-in).
  Future<MaintenanceOrder> cancelStartedMaintenance(String orderId) async {
    try {
      final response = await _client.dio.post(
        '/technicians/me/maintenance-orders/$orderId/cancel',
      );
      return MaintenanceOrder.fromJson(response.data as Map<String, dynamic>);
    } catch (e, st) {
      debugPrint('TechnicianApi.cancelStartedMaintenance failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  /// Sube la foto de evidencia (Antes | Despues) de un ticket u orden asignado y devuelve su id, que viaja en
  /// el check-in/out. multipart/form-data: el servidor valida el tipo por el contenido real, no por el nombre.
  Future<String> uploadEvidence(
    XFile photo, {
    required String kind,
    String? ticketId,
    String? orderId,
    String? assetId,
  }) async => _postEvidence(
    await MultipartFile.fromFile(photo.path, filename: 'evidencia.jpg'),
    kind: kind,
    ticketId: ticketId,
    orderId: orderId,
    assetId: assetId,
  );

  /// Sube la firma del cliente (PNG en memoria) como evidencia de kind 'Firma', con quién firmó.
  /// El destino es exactamente uno: ticket, orden o (instalaciones) activo.
  Future<String> uploadSignature(
    Uint8List png, {
    required String signerName,
    required String signerRole,
    String? ticketId,
    String? orderId,
    String? assetId,
  }) async => _postEvidence(
    MultipartFile.fromBytes(
      png,
      filename: 'firma.png',
      contentType: DioMediaType('image', 'png'),
    ),
    kind: 'Firma',
    ticketId: ticketId,
    orderId: orderId,
    assetId: assetId,
    signerName: signerName,
    signerRole: signerRole,
  );

  Future<String> _postEvidence(
    MultipartFile file, {
    required String kind,
    String? ticketId,
    String? orderId,
    String? assetId,
    String? signerName,
    String? signerRole,
  }) async {
    try {
      final form = FormData.fromMap({
        'file': file,
        'kind': kind,
        'ticketId': ?ticketId,
        'orderId': ?orderId,
        'assetId': ?assetId,
        'signerName': ?signerName,
        'signerRole': ?signerRole,
      });
      final response = await _client.dio.post(
        '/technicians/me/evidence',
        data: form,
        options: Options(
          sendTimeout: const Duration(seconds: 60),
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      return (response.data as Map<String, dynamic>)['id'] as String;
    } catch (e, st) {
      debugPrint('TechnicianApi.uploadEvidence failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  Future<TechnicianSelfStatus> checkIn(CheckInRequest request) async {
    try {
      final response = await _client.dio.post(
        '/technicians/me/check-in',
        data: request.toJson(),
      );
      return TechnicianSelfStatus.fromJson(
        response.data as Map<String, dynamic>,
      );
    } catch (e, st) {
      debugPrint('TechnicianApi.checkIn failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }

  Future<TechnicianSelfStatus> checkOut(CheckOutRequest request) async {
    try {
      final response = await _client.dio.post(
        '/technicians/me/check-out',
        data: request.toJson(),
      );
      return TechnicianSelfStatus.fromJson(
        response.data as Map<String, dynamic>,
      );
    } catch (e, st) {
      debugPrint('TechnicianApi.checkOut failed: $e\n$st');
      throw ApiClient.translate(e);
    }
  }
}
