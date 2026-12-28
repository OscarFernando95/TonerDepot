/// Visita de un técnico (TimeLog) con la ubicación registrada al llegar y al cerrar, comparada con la sede.
class TechnicianVisit {
  TechnicianVisit({
    required this.id,
    required this.kind,
    required this.startTime,
    required this.endTime,
    required this.checkInStatus,
    required this.checkInDistanceMeters,
    required this.checkOutStatus,
    required this.checkOutDistanceMeters,
    this.serviceTicketId,
    this.maintenanceOrderId,
    this.notes,
    this.clientName,
    this.clientLocationName,
    this.clientLocationAddress,
    this.cityName,
    this.assetBrandName,
    this.assetModel,
    this.assetSerialNumber,
    this.assetArea,
    this.workDescription,
    this.workStatus,
    this.priority,
    this.reportedByName,
    this.counterValue,
    this.signerName,
    this.signerRole,
    this.photoCount = 0,
  });

  final String id;
  final String kind; // Ticket | Mantenimiento | Instalación
  final DateTime startTime;
  final DateTime? endTime;

  /// EnSitio | FueraDeSitio | SinUbicacion | SedeSinCoordenadas
  final String? checkInStatus;
  final double? checkInDistanceMeters;
  final String? checkOutStatus;
  final double? checkOutDistanceMeters;

  final String? serviceTicketId;
  final String? maintenanceOrderId;

  /// Notas del técnico al cerrar.
  final String? notes;
  final String? clientName;
  final String? clientLocationName;
  final String? clientLocationAddress;
  final String? cityName;
  final String? assetBrandName;
  final String? assetModel;
  final String? assetSerialNumber;
  final String? assetArea;
  final String? workDescription;

  /// Estado actual del ticket u orden.
  final String? workStatus;
  final String? priority;
  final String? reportedByName;
  final int? counterValue;
  final String? signerName;
  final String? signerRole;
  final int photoCount;

  /// "Ricoh MP 2555", o null si el equipo no está identificado.
  String? get machine {
    final text = [assetBrandName, assetModel].nonNulls.join(' ').trim();
    return text.isEmpty ? null : text;
  }

  /// Ruta del ticket u orden atendido; null en una instalación.
  String? get detailRoute => serviceTicketId != null
      ? '/tickets/$serviceTicketId'
      : maintenanceOrderId != null
      ? '/maintenance-orders/$maintenanceOrderId'
      : null;

  factory TechnicianVisit.fromJson(Map<String, dynamic> json) =>
      TechnicianVisit(
        id: json['id'] as String,
        kind: json['serviceTicketId'] != null
            ? 'Ticket'
            : json['maintenanceOrderId'] != null
            ? 'Mantenimiento'
            : 'Instalación',
        startTime: DateTime.parse(json['startTime'] as String).toLocal(),
        endTime: json['endTime'] == null
            ? null
            : DateTime.parse(json['endTime'] as String).toLocal(),
        checkInStatus: json['checkInLocationStatus'] as String?,
        checkInDistanceMeters: (json['checkInDistanceMeters'] as num?)
            ?.toDouble(),
        checkOutStatus: json['checkOutLocationStatus'] as String?,
        checkOutDistanceMeters: (json['checkOutDistanceMeters'] as num?)
            ?.toDouble(),
        serviceTicketId: json['serviceTicketId'] as String?,
        maintenanceOrderId: json['maintenanceOrderId'] as String?,
        notes: json['notes'] as String?,
        clientName: json['clientName'] as String?,
        clientLocationName: json['clientLocationName'] as String?,
        clientLocationAddress: json['clientLocationAddress'] as String?,
        cityName: json['cityName'] as String?,
        assetBrandName: json['assetBrandName'] as String?,
        assetModel: json['assetModel'] as String?,
        assetSerialNumber: json['assetSerialNumber'] as String?,
        assetArea: json['assetArea'] as String?,
        workDescription: json['workDescription'] as String?,
        workStatus: json['workStatus'] as String?,
        priority: json['priority'] as String?,
        reportedByName: json['reportedByName'] as String?,
        counterValue: (json['counterValue'] as num?)?.toInt(),
        signerName: json['signerName'] as String?,
        signerRole: json['signerRole'] as String?,
        photoCount: json['photoCount'] as int? ?? 0,
      );
}

/// "En sitio" / "Fuera de sitio (2,3 km)" / "Sin ubicación" / "Sede sin coordenadas".
String describeLocation(String? status, double? distanceMeters) {
  switch (status) {
    case 'EnSitio':
      return 'En sitio';
    case 'FueraDeSitio':
      if (distanceMeters == null) return 'Fuera de sitio';
      return distanceMeters >= 1000
          ? 'Fuera de sitio (${(distanceMeters / 1000).toStringAsFixed(1)} km)'
          : 'Fuera de sitio (${distanceMeters.round()} m)';
    case 'SinUbicacion':
      return 'Sin ubicación';
    case 'SedeSinCoordenadas':
      return 'Sede sin coordenadas';
    default:
      return '—';
  }
}
