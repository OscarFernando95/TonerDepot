/// Pieza que el personal exige registrar para poder resolver el ticket.
class RequiredPart {
  const RequiredPart({
    required this.itemId,
    required this.itemName,
    required this.quantity,
  });

  final String itemId;
  final String itemName;
  final int quantity;

  factory RequiredPart.fromJson(Map<String, dynamic> json) => RequiredPart(
    itemId: json['itemId'] as String,
    itemName: json['itemName'] as String,
    quantity: (json['quantity'] as num).toInt(),
  );
}

class ServiceTicket {
  final String id;
  final String clientLocationId;
  final String clientLocationName;
  final String clientId;
  final String clientName;
  final String? cityName;
  final String? assetId;
  final String? assetBrandName;
  final String? assetModel;
  final String? assetSerialNumber;
  final String? assetArea;
  final int? lastMeterReading;
  final String? externalAssetBrand;
  final String? externalAssetModel;
  final num? externalAssetCounter;
  final String reportedByUserId;
  final String reportedByUserName;
  final String description;
  final String
  status; // Abierto|SinAsignar|Asignado|EnProceso|Resuelto|Cerrado|Cancelado
  /// Técnico con la visita abierta en este ticket (solo en el listado).
  final String? attendingTechnicianName;
  final String priority; // Baja|Media|Alta|Critica
  final String? technicianId;
  final String? technicianName;
  final String? resolvedAt;
  final String? closedAt;
  final String createdAt;

  /// Solo vienen en el detalle y solo para staff/técnico (ver ServiceTicketDto.cs).
  final String? resolutionNotes;
  final int? resolutionDurationMinutes;

  ServiceTicket({
    required this.id,
    required this.clientLocationId,
    required this.clientLocationName,
    required this.clientId,
    required this.clientName,
    required this.cityName,
    required this.assetId,
    required this.assetBrandName,
    required this.assetModel,
    required this.assetSerialNumber,
    this.assetArea,
    this.lastMeterReading,
    required this.externalAssetBrand,
    required this.externalAssetModel,
    required this.externalAssetCounter,
    required this.reportedByUserId,
    required this.reportedByUserName,
    required this.description,
    required this.status,
    this.attendingTechnicianName,
    required this.priority,
    required this.technicianId,
    required this.technicianName,
    required this.resolvedAt,
    required this.closedAt,
    required this.createdAt,
    this.resolutionNotes,
    this.resolutionDurationMinutes,
    this.assetUnderContract = false,
    this.requiredParts = const [],
  });

  /// Piezas obligatorias definidas por el personal: sin registrarlas el técnico no puede resolver el ticket.
  final List<RequiredPart> requiredParts;

  /// Una viñeta por pieza ("• Fusor", "• Tóner (x2)") para tarjetas y check-out.
  String get requiredPartsBullets => requiredParts
      .map(
        (p) => p.quantity > 1
            ? '• ${p.itemName} (x${p.quantity})'
            : '• ${p.itemName}',
      )
      .join('\n');

  /// Ticket sobre un equipo de un cliente externo, no catalogado en el inventario
  /// (ver comentario del mismo nombre en frontend-web/src/api/types.ts).
  /// El equipo tiene hoy un contrato vigente: de eso depende que la foto del contador sea obligatoria al cerrar.
  final bool assetUnderContract;

  bool get isExternal => assetId == null;

  /// El equipo externo puede no tener info todavía (el técnico la captura recién
  /// en el checkout) — tres estados posibles, no un booleano: catalogado, externo
  /// ya documentado, o externo aún sin datos. Espejo de TicketDetailView.vue.
  bool get hasExternalAssetInfo =>
      externalAssetBrand != null ||
      externalAssetModel != null ||
      externalAssetCounter != null;

  factory ServiceTicket.fromJson(Map<String, dynamic> json) => ServiceTicket(
    id: json['id'] as String,
    clientLocationId: json['clientLocationId'] as String,
    clientLocationName: json['clientLocationName'] as String,
    clientId: json['clientId'] as String,
    clientName: json['clientName'] as String,
    cityName: json['cityName'] as String?,
    assetId: json['assetId'] as String?,
    assetBrandName: json['assetBrandName'] as String?,
    assetModel: json['assetModel'] as String?,
    assetSerialNumber: json['assetSerialNumber'] as String?,
    assetArea: json['assetArea'] as String?,
    lastMeterReading: (json['lastMeterReading'] as num?)?.toInt(),
    assetUnderContract: json['assetUnderContract'] as bool? ?? false,
    requiredParts: [
      for (final p in (json['requiredParts'] as List<dynamic>? ?? const []))
        RequiredPart.fromJson(p as Map<String, dynamic>),
    ],
    externalAssetBrand: json['externalAssetBrand'] as String?,
    externalAssetModel: json['externalAssetModel'] as String?,
    externalAssetCounter: json['externalAssetCounter'] as num?,
    reportedByUserId: json['reportedByUserId'] as String,
    reportedByUserName: json['reportedByUserName'] as String,
    description: json['description'] as String,
    status: json['status'] as String,
    attendingTechnicianName: json['attendingTechnicianName'] as String?,
    priority: json['priority'] as String,
    technicianId: json['technicianId'] as String?,
    technicianName: json['technicianName'] as String?,
    resolvedAt: json['resolvedAt'] as String?,
    closedAt: json['closedAt'] as String?,
    createdAt: json['createdAt'] as String,
    resolutionNotes: json['resolutionNotes'] as String?,
    resolutionDurationMinutes: (json['resolutionDurationMinutes'] as num?)
        ?.toInt(),
  );
}

/// Búsqueda y filtros de la lista de tickets (espejo de TicketsListView.vue). Puro, para poder probarlo sin red.
List<ServiceTicket> filterTickets(
  List<ServiceTicket> tickets, {
  String search = '',
  String? status,
  String? priority,
}) {
  final term = search.trim().toLowerCase();
  return tickets.where((t) {
    if (status != null && t.status != status) return false;
    if (priority != null && t.priority != priority) return false;
    if (term.isEmpty) return true;
    return [
      t.description,
      t.clientName,
      t.clientLocationName,
      t.assetSerialNumber,
      t.assetBrandName,
      t.assetModel,
    ].any((v) => v != null && v.toLowerCase().contains(term));
  }).toList();
}
