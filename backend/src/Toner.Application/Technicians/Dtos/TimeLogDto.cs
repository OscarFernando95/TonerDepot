namespace Toner.Application.Technicians.Dtos;

public class TimeLogDto
{
    public Guid Id { get; set; }
    public Guid? ServiceTicketId { get; set; }
    public Guid? MaintenanceOrderId { get; set; }
    public DateTime StartTime { get; set; }
    public DateTime? EndTime { get; set; }
    public string? Notes { get; set; }

    // Ubicación al llegar / al cerrar frente a la sede. Estado: EnSitio | FueraDeSitio | SinUbicacion |
    // SedeSinCoordenadas. Distancia en metros (null si no se pudo calcular).
    public string? CheckInLocationStatus { get; set; }
    public double? CheckInDistanceMeters { get; set; }
    public string? CheckOutLocationStatus { get; set; }
    public double? CheckOutDistanceMeters { get; set; }

    // Detalle del trabajo atendido, para auditar la visita sin abrir el ticket u orden (ver VisitDetails).
    // "Ticket" | "Mantenimiento" | "Instalacion"
    public string WorkType { get; set; } = string.Empty;
    public string? ClientName { get; set; }
    public string? ClientLocationName { get; set; }
    public string? ClientLocationAddress { get; set; }
    public string? CityName { get; set; }
    public Guid? AssetId { get; set; }
    public string? AssetBrandName { get; set; }
    public string? AssetModel { get; set; }
    public string? AssetSerialNumber { get; set; }
    public string? AssetArea { get; set; }
    // Descripción del ticket o de la orden, y su estado actual (no el que tenía durante la visita).
    public string? WorkDescription { get; set; }
    public string? WorkStatus { get; set; }
    public string? Priority { get; set; }
    public string? ReportedByName { get; set; }
    // Contador registrado por el técnico durante la visita.
    public long? CounterValue { get; set; }
    public string? SignerName { get; set; }
    public string? SignerRole { get; set; }
    public int PhotoCount { get; set; }
}
