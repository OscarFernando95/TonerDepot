using Microsoft.EntityFrameworkCore;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Paging;
using Toner.Application.Inventory.Dtos;
using Toner.Domain.Entities;

namespace Toner.Application.Inventory;

// Pedidos de repuestos y tóner del técnico al staff.
public partial class InventoryConsumptionService
{
    public async Task<PartRequestDto> RequestPartAsync(CreatePartRequest request, Guid userId, CancellationToken cancellationToken = default)
    {
        var technicianId = await _db.Technicians.Where(t => t.UserId == userId).Select(t => (Guid?)t.Id).FirstOrDefaultAsync(cancellationToken)
            ?? throw new ForbiddenException("Solo un técnico puede pedir repuestos.");
        var item = await _db.InventoryItems.Where(i => i.Id == request.ItemId && i.IsActive).Select(i => new { i.Id, i.MinimumStock }).FirstOrDefaultAsync(cancellationToken)
            ?? throw new NotFoundException(nameof(InventoryItem), request.ItemId);

        var existing = await _db.PartRequests
            .Where(r => r.TechnicianId == technicianId && r.InventoryItemId == item.Id && r.AttendedAt == null)
            .Select(r => (Guid?)r.Id)
            .FirstOrDefaultAsync(cancellationToken);
        if (existing.HasValue)
        {
            return await Project(_db.PartRequests.Where(r => r.Id == existing.Value)).FirstAsync(cancellationToken);
        }

        Source source;
        if (request.InventoryLocationId.HasValue)
        {
            var location = await _db.InventoryLocations
                .Where(l => l.Id == request.InventoryLocationId.Value)
                .Select(l => new { l.Id, l.ZoneId, Name = l.Zone != null ? l.Zone.Name : l.Name ?? "Bodega principal" })
                .FirstOrDefaultAsync(cancellationToken)
                ?? throw new NotFoundException(nameof(InventoryLocation), request.InventoryLocationId.Value);
            var covered = location.ZoneId.HasValue
                && await _db.TechnicianZones.AnyAsync(z => z.TechnicianId == technicianId && z.ZoneId == location.ZoneId.Value, cancellationToken);
            if (!covered)
            {
                throw new ForbiddenException("Esa bodega no es de tu zona.");
            }

            source = new Source(location.Id, location.Name, false);
        }
        else
        {
            source = await ResolveSourceAsync(request.AssetId, request.ClientLocationId, cancellationToken);
        }

        var stock = (await BalancesAsync(source.LocationId, new[] { item.Id }, cancellationToken)).GetValueOrDefault(item.Id);
        if (!IsBelowMinimum(stock, item.MinimumStock))
        {
            throw new ConflictException("Ese ítem todavía no llegó al mínimo: no hace falta pedirlo.");
        }

        var entity = new PartRequest
        {
            TechnicianId = technicianId,
            InventoryItemId = item.Id,
            InventoryLocationId = source.LocationId,
            StockAtRequest = stock
        };
        _db.PartRequests.Add(entity);
        await _db.SaveChangesAsync(cancellationToken);

        return await Project(_db.PartRequests.Where(r => r.Id == entity.Id)).FirstAsync(cancellationToken);
    }

    public async Task<PagedResult<PartRequestDto>> ListOpenPartRequestsAsync(int? page, int? pageSize, CancellationToken cancellationToken = default)
    {
        return await Project(_db.PartRequests.Where(r => r.AttendedAt == null).OrderBy(r => r.CreatedAt).ThenBy(r => r.Id))
            .ToOffsetPageAsync(page, pageSize, cancellationToken);
    }

    public async Task AttendPartRequestAsync(Guid id, Guid userId, CancellationToken cancellationToken = default)
    {
        var entity = await _db.PartRequests.FirstOrDefaultAsync(r => r.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(PartRequest), id);
        if (entity.AttendedAt is not null)
        {
            return;
        }

        entity.AttendedAt = DateTime.UtcNow;
        entity.AttendedByUserId = userId;
        await _db.SaveChangesAsync(cancellationToken);
    }

    // Mismo criterio que la alerta de stock bajo: en el mínimo o por debajo. Un mínimo en 0 es "sin alerta": nunca ofrece pedir.
    private static bool IsBelowMinimum(int stock, int minimum) => minimum > 0 && stock <= minimum;

    // (puede pedir, ya pedido) por ítem. Vacío si quien consulta no es un técnico.
    private async Task<Dictionary<Guid, (bool CanRequest, bool Requested)>> RequestStatesAsync(
        Guid? userId, IReadOnlyDictionary<Guid, int> stockByItem, CancellationToken cancellationToken)
    {
        var states = new Dictionary<Guid, (bool, bool)>();
        if (userId is null || stockByItem.Count == 0)
        {
            return states;
        }

        var technicianId = await _db.Technicians.Where(t => t.UserId == userId.Value).Select(t => (Guid?)t.Id).FirstOrDefaultAsync(cancellationToken);
        if (technicianId is null)
        {
            return states;
        }

        var ids = stockByItem.Keys.ToList();
        var minimums = await _db.InventoryItems.Where(i => ids.Contains(i.Id)).Select(i => new { i.Id, i.MinimumStock }).ToListAsync(cancellationToken);
        var open = await _db.PartRequests
            .Where(r => r.TechnicianId == technicianId && r.AttendedAt == null && ids.Contains(r.InventoryItemId))
            .Select(r => r.InventoryItemId)
            .ToListAsync(cancellationToken);

        foreach (var item in minimums)
        {
            var requested = open.Contains(item.Id);
            states[item.Id] = (!requested && IsBelowMinimum(stockByItem[item.Id], item.MinimumStock), requested);
        }

        return states;
    }

    private IQueryable<PartRequestDto> Project(IQueryable<PartRequest> query) =>
        query.Select(r => new PartRequestDto
        {
            Id = r.Id,
            TechnicianId = r.TechnicianId,
            TechnicianName = r.Technician.User.FullName,
            ItemId = r.InventoryItemId,
            ItemName = r.InventoryItem.Name,
            LocationName = r.InventoryLocation.Zone != null ? r.InventoryLocation.Zone.Name : r.InventoryLocation.Name ?? "Bodega principal",
            StockAtRequest = r.StockAtRequest,
            CreatedAt = r.CreatedAt
        });
}
