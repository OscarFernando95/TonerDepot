/// Foto de evidencia (antes / después) de un ticket u orden. El contenido se pide aparte, autenticado.
class EvidenceItem {
  EvidenceItem({
    required this.id,
    required this.kind,
    required this.uploadedAt,
    this.contentPurgedAt,
    this.assetId,
    this.signerName,
    this.signerRole,
  });

  final String id;
  final String kind; // Antes | Despues | Contador | Firma
  final DateTime uploadedAt;

  /// Con valor: el archivo se borró por la política de retención (AUDIT.md H-44) y ya no se puede descargar.
  final DateTime? contentPurgedAt;

  /// Destino de la firma de una instalación, y quién firmó (solo kind Firma).
  final String? assetId;
  final String? signerName;
  final String? signerRole;

  /// "Nombre - Cargo" de quien firmó, o null si no hay datos.
  String? get signerLabel {
    final parts = [
      signerName,
      signerRole,
    ].whereType<String>().where((s) => s.trim().isNotEmpty);
    return parts.isEmpty ? null : parts.join(' - ');
  }

  bool get isPurged => contentPurgedAt != null;

  factory EvidenceItem.fromJson(Map<String, dynamic> json) => EvidenceItem(
    id: json['id'] as String,
    kind: json['kind'] as String,
    uploadedAt: DateTime.parse(json['uploadedAt'] as String).toLocal(),
    contentPurgedAt: json['contentPurgedAt'] == null
        ? null
        : DateTime.parse(json['contentPurgedAt'] as String).toLocal(),
    assetId: json['assetId'] as String?,
    signerName: json['signerName'] as String?,
    signerRole: json['signerRole'] as String?,
  );
}
