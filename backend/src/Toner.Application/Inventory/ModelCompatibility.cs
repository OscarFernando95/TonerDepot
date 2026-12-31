using Microsoft.EntityFrameworkCore;
using Toner.Application.Common.Interfaces;
using Toner.Domain.Entities;

namespace Toner.Application.Inventory;

// Regla única de compatibilidad ítem ↔ modelo: universal, con el modelo marcado, o parte del kit base efectivo del modelo.
// La usan el consumo en visita y los filtros por modelo del inventario.
internal static class ModelCompatibility
{
    public static async Task<IQueryable<InventoryItem>> OnlyForModelAsync(
        this IQueryable<InventoryItem> query, IApplicationDbContext db, IBaseKitService kits, Guid modelId, CancellationToken cancellationToken)
    {
        // Lanza NotFoundException si el modelo no existe.
        var kitIds = (await kits.GetModelKitAsync(modelId, cancellationToken)).Where(k => !k.Excluded).Select(k => k.ItemId).ToList();
        return query.Where(i => i.IsUniversal
            || kitIds.Contains(i.Id)
            || db.InventoryItemModels.Any(l => l.InventoryItemId == i.Id && l.AssetModelId == modelId));
    }
}
