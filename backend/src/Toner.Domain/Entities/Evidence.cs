using Toner.Domain.Enums;
using Toner.Domain.Common;

namespace Toner.Domain.Entities;

// Evidencia subida por el técnico (fotos y firma del cliente). Exactamente uno de ServiceTicketId / MaintenanceOrderId / AssetId debe
// estar presente; AssetId es solo para la firma de una instalación, que no tiene ticket ni orden.
public class Evidence : BaseEntity
{
    // Denormalizado para la política RLS (mismo patrón que TimeLog): se CAPTURA AL ESCRIBIR desde el
    // ticket u orden. NOT NULL: toda evidencia nace de un padre que siempre tiene cliente.
    public Guid ClientId { get; set; }

    public EvidenceKind Kind { get; set; }
    public long SizeBytes { get; set; }

    // El check-in/out al que quedó atada la foto (null mientras solo está subida).
    public Guid? TimeLogId { get; set; }

    public Guid? ServiceTicketId { get; set; }
    public ServiceTicket? ServiceTicket { get; set; }

    public Guid? MaintenanceOrderId { get; set; }
    public MaintenanceOrder? MaintenanceOrder { get; set; }

    // Instalación de un activo (firma del cliente al instalar): el TimeLog de una instalación también cuelga del activo.
    public Guid? AssetId { get; set; }
    public Asset? Asset { get; set; }

    // Solo en Kind = Firma: quién firmó por el cliente y su cargo (los escribe esa persona en la pantalla de firma).
    public string? SignerName { get; set; }
    public string? SignerRole { get; set; }

    // Ruta/clave dentro del contenedor de blobs, no una URL firmada (esa se genera al servir la evidencia).
    public string FileUrl { get; set; } = string.Empty;
    public string FileName { get; set; } = string.Empty;
    public string ContentType { get; set; } = string.Empty;

    public Guid UploadedByUserId { get; set; }
    public User UploadedByUser { get; set; } = null!;

    public DateTime UploadedAt { get; set; } = DateTime.UtcNow;

    // Cuándo se borró el archivo de Blob por la política de retención (AUDIT.md H-44). Nulo = el archivo existe.
    // La fila se CONSERVA (quién, cuándo, de qué tipo, para qué ticket/orden) como prueba de que la visita tuvo fotos.
    public DateTime? ContentPurgedAt { get; set; }
}
