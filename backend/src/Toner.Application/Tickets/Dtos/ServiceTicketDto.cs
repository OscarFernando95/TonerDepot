namespace Toner.Application.Tickets.Dtos;

public class ServiceTicketDto
{
    public Guid Id { get; set; }
    public Guid ClientLocationId { get; set; }
    public string ClientLocationName { get; set; } = string.Empty;
    public Guid ClientId { get; set; }
    public string ClientName { get; set; } = string.Empty;
    public string? CityName { get; set; }
    public Guid? AssetId { get; set; }
    public string? AssetBrandName { get; set; }
    public string? AssetModel { get; set; }
    public string? AssetSerialNumber { get; set; }

    // Área donde está la máquina dentro de la sede.
    public string? AssetArea { get; set; }

    // El activo tiene hoy un contrato vigente: de eso depende que la foto del contador sea obligatoria al cerrar.
    public bool AssetUnderContract { get; set; }

    // Última lectura de contador del activo: precarga el campo de contador del check-out.
    public long? LastMeterReading { get; set; }
    public string? ExternalAssetBrand { get; set; }
    public string? ExternalAssetModel { get; set; }
    public long? ExternalAssetCounter { get; set; }
    public Guid ReportedByUserId { get; set; }
    public string ReportedByUserName { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public string Status { get; set; } = string.Empty;
    public string Priority { get; set; } = string.Empty;
    public Guid? TechnicianId { get; set; }
    public string? TechnicianName { get; set; }

    // Primer nombre y primer apellido del técnico con la visita abierta en este ticket. Solo en el listado y nunca
    // para el rol Cliente.
    public string? AttendingTechnicianName { get; set; }
    public DateTime? ResolvedAt { get; set; }
    public DateTime? ClosedAt { get; set; }
    public string? ReopenReason { get; set; }
    // El equipo del ticket lleva contador (impresora): en una visita reabierta se exige su lectura.
    public bool AssetHasCounter { get; set; }
    public DateTime? ReopenedAt { get; set; }

    // Solo se llenan en el detalle (GetByIdAsync) y solo para staff/técnico: resumen del trabajo del
    // técnico al cerrar (TimeLog.Notes) y suma de minutos de sus visitas cerradas.
    public string? ResolutionNotes { get; set; }
    public int? ResolutionDurationMinutes { get; set; }
    public DateTime CreatedAt { get; set; }

    // Piezas obligatorias que definió el personal: el técnico no puede resolver el ticket sin registrarlas.
    public List<TicketRequiredPartDto> RequiredParts { get; set; } = new();

    // Lo que salió del inventario en las visitas de este ticket. Solo en el detalle y solo para staff.
    public List<TicketConsumedPartDto> ConsumedParts { get; set; } = new();
}

public class TicketConsumedPartDto
{
    public string ItemName { get; set; } = string.Empty;
    public int Quantity { get; set; }
    public string? Unit { get; set; }
    public string SourceName { get; set; } = string.Empty;
    public string? RegisteredByName { get; set; }
    public bool? DeliveredToUser { get; set; }
    public DateTime OccurredAt { get; set; }
}
