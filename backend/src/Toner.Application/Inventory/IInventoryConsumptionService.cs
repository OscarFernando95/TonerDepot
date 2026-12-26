using Toner.Application.Common;
using Toner.Application.Common.Paging;
using Toner.Application.Inventory.Dtos;

namespace Toner.Application.Inventory;

// A qué visita pertenece un consumo: de ahí salen el cliente, la máquina y el contador del movimiento.
public sealed record VisitConsumption(
    Guid? ClientId, Guid? AssetId, Guid? MaintenanceOrderId, Guid? ServiceTicketId, Guid? TimeLogId, long? CounterValue, Guid UserId);

public interface IInventoryConsumptionService
{
    // Agrega (SIN guardar) los movimientos de consumo de las piezas usadas en una visita, descontando del inventario de
    // la zona del equipo. El caller los persiste en su propio SaveChanges (misma operación de negocio), dentro de
    // IStockLock.RunInStockTransactionAsync. Si alguna pieza no tiene saldo suficiente lanza ConflictException y no
    // agrega nada: el inventario nunca queda en negativo (AUDIT.md H-41).
    Task PrepareVisitConsumptionAsync(
        VisitConsumption visit, IReadOnlyList<UsedPartRequest> parts, CancellationToken cancellationToken = default);

    // Kit base (efectivo) del modelo del equipo, con el saldo de la ubicación de donde se descontaría.
    // clientLocationId es el respaldo cuando no hay assetId (ticket de equipo no catalogado): resuelve la zona por
    // la sede del ticket en vez de caer directo a la bodega principal.
    /// <summary>Saldo de cada ítem en la ubicación (zona o principal) que atiende el equipo/sede indicados.</summary>
    Task<Dictionary<Guid, int>> GetStockAsync(Guid? assetId, Guid? clientLocationId, IReadOnlyCollection<Guid> itemIds, CancellationToken cancellationToken = default);

    Task<VisitKitDto> GetKitForAssetAsync(Guid? assetId, Guid? clientLocationId = null, CancellationToken cancellationToken = default, Guid? requesterUserId = null);

    // Búsqueda de repuestos con el saldo de esa misma ubicación.
    Task<PagedResult<PartOptionDto>> SearchPartsAsync(Guid? assetId, string? search, int? page, int? pageSize, CancellationToken cancellationToken = default, string? category = null, Guid? clientLocationId = null, Guid? requesterUserId = null);

    // Tóner entregado o cambiado en una máquina. Un técnico solo puede en las máquinas que tiene vinculadas.
    Task<TonerEntryDto> RegisterTonerAsync(RegisterTonerRequest request, RequestingUser requester, CancellationToken cancellationToken = default);
    Task<PagedResult<TonerEntryDto>> ListTonerAsync(
        Guid assetId, DateTime? from, DateTime? to, string? cursor, int? pageSize, RequestingUser requester, CancellationToken cancellationToken = default);

    // Idempotente: si el técnico ya tiene un pedido abierto del ítem, devuelve ese.
    Task<PartRequestDto> RequestPartAsync(CreatePartRequest request, Guid userId, CancellationToken cancellationToken = default);
    Task<PagedResult<PartRequestDto>> ListOpenPartRequestsAsync(int? page, int? pageSize, CancellationToken cancellationToken = default);
    Task AttendPartRequestAsync(Guid id, Guid userId, CancellationToken cancellationToken = default);
}
