using Toner.Domain.Common;

namespace Toner.Domain.Entities;

// Pedido de reposición que hace un técnico cuando el saldo de un ítem en su zona está por debajo del mínimo del catálogo.
// Queda abierto hasta que el staff lo marca como atendido. No tiene datos de clientes (por eso no lleva RLS).
public class PartRequest : BaseEntity
{
    public Guid TechnicianId { get; set; }
    public Technician Technician { get; set; } = null!;

    public Guid InventoryItemId { get; set; }
    public InventoryItem InventoryItem { get; set; } = null!;

    // Ubicación cuyo saldo estaba bajo al pedir, y ese saldo.
    public Guid InventoryLocationId { get; set; }
    public InventoryLocation InventoryLocation { get; set; } = null!;
    public int StockAtRequest { get; set; }

    public DateTime? AttendedAt { get; set; }
    public Guid? AttendedByUserId { get; set; }
}
