using Microsoft.EntityFrameworkCore;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Paging;
using Toner.Application.Inventory.Dtos;
using Toner.Domain.Enums;

namespace Toner.Application.Inventory;

// Lo que ve un técnico, solo lectura: las bodegas de SUS zonas. A nivel de base de datos el técnico es personal interno
// (RLS no lo acota), así que el límite lo pone este archivo: toda consulta pasa por MyZoneScopeAsync.
public partial class InventoryService
{
    public async Task<IReadOnlyList<InventoryLocationDto>> ListMyZoneLocationsAsync(Guid userId, CancellationToken cancellationToken = default)
    {
        var mine = (await MyZoneScopeAsync(userId, null, cancellationToken)).ToHashSet();
        return (await ListLocationsAsync(cancellationToken)).Where(l => mine.Contains(l.Id)).ToList();
    }

    public async Task<PagedResult<StockRowDto>> ListMyZoneStockAsync(
        Guid userId, Guid? locationId, string? search, int? page, int? pageSize, CancellationToken cancellationToken = default)
    {
        var scope = await MyZoneScopeAsync(userId, locationId, cancellationToken);
        return await ListStockAsync(null, null, null, false, page, pageSize, null, cancellationToken, search, scope);
    }

    // consumption: true = en qué se gastó; false = lo que entró, salió por traspaso o se ajustó.
    public async Task<PagedResult<InventoryMovementDto>> ListMyZoneMovementsAsync(
        Guid userId, Guid? locationId, bool consumption, string? search, string? cursor, int? pageSize,
        CancellationToken cancellationToken = default)
    {
        var scope = await MyZoneScopeAsync(userId, locationId, cancellationToken);
        return await ListMovementsAsync(null, null, cursor, pageSize, cancellationToken, search, scope, consumption);
    }

    private async Task<List<Guid>> MyZoneScopeAsync(Guid userId, Guid? locationId, CancellationToken cancellationToken)
    {
        var technicianId = await _db.Technicians.Where(t => t.UserId == userId).Select(t => (Guid?)t.Id).FirstOrDefaultAsync(cancellationToken)
            ?? throw new ForbiddenException("Tu usuario no es de un técnico.");
        var zoneIds = await _db.TechnicianZones.Where(z => z.TechnicianId == technicianId).Select(z => z.ZoneId).ToListAsync(cancellationToken);
        var locationIds = await _db.InventoryLocations
            .Where(l => l.ZoneId != null && zoneIds.Contains(l.ZoneId.Value))
            .Select(l => l.Id)
            .ToListAsync(cancellationToken);

        if (locationId is null)
        {
            return locationIds;
        }

        if (!locationIds.Contains(locationId.Value))
        {
            throw new ForbiddenException("Esa bodega no es de tu zona.");
        }

        return new List<Guid> { locationId.Value };
    }
}
