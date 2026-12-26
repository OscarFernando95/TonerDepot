using Toner.Domain.Common;

namespace Toner.Domain.Entities;

// Pieza que el personal (Administrador/Coordinador) exige cambiar en un ticket: el técnico no puede resolverlo sin
// registrarla (cantidad mínima) en el check-out. Solo el personal la puede quitar.
//
// ClientId se CAPTURA AL ESCRIBIR desde el ticket (ServiceTicket.ClientId) para que la política RLS compare una columna
// propia y sargable, igual que MaintenanceOrderComment.
public class TicketRequiredPart : BaseEntity
{
    public Guid ServiceTicketId { get; set; }
    public ServiceTicket ServiceTicket { get; set; } = null!;

    public Guid ClientId { get; set; }

    public Guid InventoryItemId { get; set; }
    public InventoryItem InventoryItem { get; set; } = null!;

    public int Quantity { get; set; } = 1;
}
