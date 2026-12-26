namespace Toner.Application.Maintenance.Dtos;

public class MaintenanceOrderDto
{
    public Guid Id { get; set; }
    public Guid MaintenanceScheduleId { get; set; }
    public Guid AssetId { get; set; }
    public string AssetBrandName { get; set; } = string.Empty;
    public string AssetModel { get; set; } = string.Empty;
    public string AssetSerialNumber { get; set; } = string.Empty;
    public string Status { get; set; } = string.Empty;
    public Guid? TechnicianId { get; set; }
    public string? TechnicianName { get; set; }

    // Primer nombre y primer apellido del técnico con la visita abierta en esta orden. Solo en el listado y nunca
    // para el rol Cliente.
    public string? AttendingTechnicianName { get; set; }
    public string? ClientName { get; set; }
    public string? ClientLocationName { get; set; }
    public string? CityName { get; set; }

    // Área donde está la máquina dentro de la sede.
    public string? AssetArea { get; set; }
    public bool IncludesGeneral { get; set; }
    public bool IncludesUnits { get; set; }
    public bool IncludesConsumables { get; set; }

    // Pedida a demanda por el staff (no por umbral del cronograma), con el motivo que dio.
    public bool IsManual { get; set; }

    // La inició el propio técnico asignado (la pidió él, no el staff): es la única que él puede cancelar mientras siga
    // Asignada (POST /technicians/me/maintenance-orders/{id}/cancel).
    public bool IsSelfStarted { get; set; }
    public string? Reason { get; set; }

    // Notas que dejó el técnico al cerrar su última visita a esta orden (opcionales).
    public string? ResolutionNotes { get; set; }

    // Qué se debe hacer y por qué se generó la orden (tiempo, contador o a demanda).
    public string? Description { get; set; }

    // Última lectura de contador registrada del activo (null si nunca se ha registrado una).
    public long? LastMeterReading { get; set; }
    public DateTime? LastMeterReadingDate { get; set; }
    public DateTime ScheduledDate { get; set; }

    // Cuándo planea hacerlo el técnico (UTC), si ya lo programó, y el movimiento más reciente del hilo de comentarios.
    public DateTime? PlannedAt { get; set; }
    public DateTime? LastCommentAt { get; set; }
    public int CommentCount { get; set; }
    public DateTime? CompletedAt { get; set; }
    public DateTime CreatedAt { get; set; }
}
