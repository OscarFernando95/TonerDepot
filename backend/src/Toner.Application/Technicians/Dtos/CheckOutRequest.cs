namespace Toner.Application.Technicians.Dtos;

public class CheckOutRequest
{
    // true (default): el trabajo quedó terminado, se marca Resuelto/Completada.
    // false: el técnico solo se libera (pausa, fin de turno, etc.), el ticket/orden sigue EnProceso.
    public bool Resolved { get; set; } = true;

    public string? Notes { get; set; }

    // Ubicación del técnico al cerrar (ver CheckInRequest).
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }
    public double? AccuracyMeters { get; set; }

    // Foto "después" ya subida. Obligatoria cuando se resuelve un ticket u orden (Resolved = true).
    public Guid? AfterEvidenceId { get; set; }

    // Foto del contador ya subida (kind Contador). Obligatoria cuando el cierre de un ticket u orden registra una
    // lectura (InitialCounterValue): la foto es la prueba de que el número es el que marcaba el equipo.
    public Guid? CounterEvidenceId { get; set; }

    // Firma del cliente ya subida (kind Firma). Obligatoria cuando se resuelve un ticket u orden (Resolved = true): el cliente
    // firma en el teléfono del técnico al finalizar el soporte y la firma viaja con las fotos.
    public Guid? SignatureEvidenceId { get; set; }

    // InitialCounterValue/InitialCounterDate: el contador registrado al cerrar la visita. Obligatorios
    // cuando se cierra una instalación de activo o una orden de mantenimiento (Resolved = true) — es el
    // dato que mantiene actualizado el cronograma. Opcionales al cerrar un ticket de soporte (no toda
    // visita correctiva implica estar frente al contador).
    public string? Area { get; set; }
    public long? InitialCounterValue { get; set; }
    public DateTime? InitialCounterDate { get; set; }

    // Piezas usadas en la visita (el kit base marcado y los repuestos agregados). Solo en tickets y órdenes; salen del
    // inventario de la zona del equipo. Si no hay saldo, la visita igual se cierra y queda un aviso de stock negativo.
    public IReadOnlyList<Toner.Application.Inventory.Dtos.UsedPartRequest> Parts { get; set; } = Array.Empty<Toner.Application.Inventory.Dtos.UsedPartRequest>();

    // Obligatorios solo en la rama de instalación. UnitsMaintenanceDone e "insumos nuevos" son mutuamente
    // excluyentes: false implica insumos nuevos (offset 0); true implica que se conoce cuánto uso ya
    // traen los insumos instalados en esas unidades (ExistingConsumablesPrints).
    public bool? GeneralMaintenanceDone { get; set; }
    public bool? UnitsMaintenanceDone { get; set; }
    public long? ExistingConsumablesPrints { get; set; }

    // Totalmente opcionales: solo tienen efecto al cerrar un ticket que no tiene Asset asociado (cliente
    // externo con equipo no catalogado) — le permiten al técnico dejar constancia de qué equipo era.
    public string? ExternalAssetBrand { get; set; }
    public string? ExternalAssetModel { get; set; }
    public long? ExternalAssetCounter { get; set; }
}
