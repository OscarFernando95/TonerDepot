using Microsoft.EntityFrameworkCore;
using Toner.Application.Common;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Interfaces;
using Toner.Application.Common.Paging;
using Toner.Application.Inventory.Dtos;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Inventory;

public partial class InventoryService : IInventoryService
{
    private const int MaxBagsPerEntry = 1000;

    private readonly IApplicationDbContext _db;

    private readonly IStockLock _stockLock;

    private readonly IBaseKitService _kits;

    public InventoryService(IApplicationDbContext db, IStockLock stockLock, IBaseKitService kits)
    {
        _db = db;
        _kits = kits;
        _stockLock = stockLock;
    }

    // ── Catálogo ─────────────────────────────────────────────────────────────────────────────────

    public async Task<PagedResult<InventoryItemDto>> ListItemsAsync(
        string? search, string? category, bool activeOnly, int? page, int? pageSize, Guid? modelId = null,
        CancellationToken cancellationToken = default)
    {
        var query = _db.InventoryItems.AsQueryable();

        if (modelId.HasValue)
        {
            query = await query.OnlyForModelAsync(_db, _kits, modelId.Value, cancellationToken);
        }

        if (activeOnly)
        {
            query = query.Where(i => i.IsActive);
        }

        if (!string.IsNullOrWhiteSpace(category))
        {
            var parsed = EnumParsing.ParseOrThrow<InventoryCategory>(category, nameof(category));
            query = query.Where(i => i.Category == parsed);
        }

        if (!string.IsNullOrWhiteSpace(search))
        {
            var term = search.Trim().ToLower();
            query = query.Where(i => i.Name.ToLower().Contains(term));
        }

        var result = await query
            .OrderBy(i => i.Name)
            .Select(i => new InventoryItemDto
            {
                Id = i.Id, Name = i.Name, Category = i.Category.ToString(), Unit = i.Unit, GramsPerBag = i.GramsPerBag,
                UnitCost = i.UnitCost, MinimumStock = i.MinimumStock, IsActive = i.IsActive, IsUniversal = i.IsUniversal
            })
            .ToOffsetPageAsync(page, pageSize, cancellationToken);

        await FillCompatibilityAsync(result.Items, cancellationToken);
        return result;
    }

    public async Task<InventoryItemDto> CreateItemAsync(CreateInventoryItemRequest request, CancellationToken cancellationToken = default)
    {
        var name = request.Name.Trim();
        await EnsureNameAvailableAsync(name, null, cancellationToken);

        var item = new InventoryItem
        {
            Name = name,
            Category = EnumParsing.ParseOrThrow<InventoryCategory>(request.Category, nameof(request.Category)),
            Unit = string.IsNullOrWhiteSpace(request.Unit) ? null : request.Unit.Trim(),
            GramsPerBag = request.GramsPerBag,
            UnitCost = request.UnitCost,
            MinimumStock = request.MinimumStock,
            IsUniversal = request.IsUniversal
        };
        ApplyRevealerRules(item);
        _db.InventoryItems.Add(item);
        await PrepareCompatibilityAsync(item, request.CompatibleModelIds, cancellationToken);
        await _db.SaveChangesAsync(cancellationToken);

        return await WithCompatibilityAsync(item, cancellationToken);
    }

    public async Task<InventoryItemDto> UpdateItemAsync(Guid id, UpdateInventoryItemRequest request, CancellationToken cancellationToken = default)
    {
        var item = await _db.InventoryItems.FirstOrDefaultAsync(i => i.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(InventoryItem), id);

        var name = request.Name.Trim();
        await EnsureNameAvailableAsync(name, id, cancellationToken);

        var newCategory = EnumParsing.ParseOrThrow<InventoryCategory>(request.Category, nameof(request.Category));
        if (newCategory != item.Category && (newCategory == InventoryCategory.Revelador || item.Category == InventoryCategory.Revelador)
            && await HasHistoryAsync(id, cancellationToken))
        {
            // El saldo y el kit de un ítem con historia están en otra unidad: cambiarlo a/desde gramos los reinterpretaría.
            throw new ConflictException(
                "Un ítem con movimientos o en un kit no puede pasar a (o dejar de ser) Revelador porque su saldo cambiaría de unidad. " +
                "Crea un ítem nuevo con la categoría correcta y desactiva este.");
        }

        item.Name = name;
        item.Category = newCategory;
        item.Unit = string.IsNullOrWhiteSpace(request.Unit) ? null : request.Unit.Trim();
        item.GramsPerBag = request.GramsPerBag;
        ApplyRevealerRules(item);
        item.UnitCost = request.UnitCost;
        item.MinimumStock = request.MinimumStock;
        item.IsActive = request.IsActive;
        item.IsUniversal = request.IsUniversal ?? item.IsUniversal;
        await PrepareCompatibilityAsync(item, request.CompatibleModelIds, cancellationToken);
        await _db.SaveChangesAsync(cancellationToken);

        return await WithCompatibilityAsync(item, cancellationToken);
    }

    // ── Ubicaciones ──────────────────────────────────────────────────────────────────────────────

    // Se ordena sobre la entidad ANTES de proyectar: ordenar por el DTO (Kind = enum.ToString()) no se traduce a SQL.
    public async Task<IReadOnlyList<InventoryLocationDto>> ListLocationsAsync(CancellationToken cancellationToken = default) =>
        await LocationProjection(
                _db.InventoryLocations
                    .OrderBy(l => l.Kind)
                    .ThenBy(l => l.Zone != null ? l.Zone.Name : l.Name))
            .ToListAsync(cancellationToken);

    public async Task<InventoryLocationDto> UpdateMainLocationAsync(UpdateMainLocationRequest request, CancellationToken cancellationToken = default)
    {
        var main = await _db.InventoryLocations.FirstOrDefaultAsync(l => l.Kind == InventoryLocationKind.Principal, cancellationToken)
            ?? throw new NotFoundException(nameof(InventoryLocation), "principal");

        if (request.CityId.HasValue && !await _db.Cities.AnyAsync(c => c.Id == request.CityId.Value, cancellationToken))
        {
            throw new NotFoundException(nameof(City), request.CityId.Value);
        }

        main.Name = request.Name.Trim();
        main.Address = string.IsNullOrWhiteSpace(request.Address) ? null : request.Address.Trim();
        main.CityId = request.CityId;
        await _db.SaveChangesAsync(cancellationToken);

        return await LocationProjection(_db.InventoryLocations.Where(l => l.Id == main.Id)).FirstAsync(cancellationToken);
    }

    private static IQueryable<InventoryLocationDto> LocationProjection(IQueryable<InventoryLocation> query) =>
        query.Select(l => new InventoryLocationDto
        {
            Id = l.Id,
            Kind = l.Kind.ToString(),
            Name = l.Zone != null ? l.Zone.Name : (l.Name ?? "Bodega principal"),
            ZoneId = l.ZoneId,
            Address = l.Address,
            CityId = l.CityId,
            CityName = l.City != null ? l.City.Name : null
        });

    // ── Saldos y movimientos ─────────────────────────────────────────────────────────────────────

    public async Task<PagedResult<StockRowDto>> ListStockAsync(
        Guid? locationId, Guid? itemId, string? category, bool onlyLow, int? page, int? pageSize, Guid? modelId = null,
        CancellationToken cancellationToken = default, string? search = null, IReadOnlyCollection<Guid>? locationScope = null)
    {
        var balances = _db.InventoryMovements
            .GroupBy(m => new { m.InventoryLocationId, m.InventoryItemId })
            .Select(g => new { g.Key.InventoryLocationId, g.Key.InventoryItemId, Quantity = g.Sum(m => m.Delta) });

        var joined = from b in balances
                     join i in _db.InventoryItems on b.InventoryItemId equals i.Id
                     join l in _db.InventoryLocations on b.InventoryLocationId equals l.Id
                     select new { b.Quantity, Item = i, Location = l };

        // Los filtros van sobre las entidades (no sobre el DTO proyectado): comparar Category.ToString() o campos
        // calculados después del Select no siempre se traduce a SQL.
        if (locationId.HasValue) joined = joined.Where(r => r.Location.Id == locationId.Value);
        if (locationScope != null) joined = joined.Where(r => locationScope.Contains(r.Location.Id));
        if (itemId.HasValue) joined = joined.Where(r => r.Item.Id == itemId.Value);
        if (!string.IsNullOrWhiteSpace(search))
        {
            var term = search.Trim().ToLower();
            joined = joined.Where(r => r.Item.Name.ToLower().Contains(term));
        }

        if (modelId.HasValue)
        {
            var compatible = await _db.InventoryItems.AsQueryable().OnlyForModelAsync(_db, _kits, modelId.Value, cancellationToken);
            joined = joined.Where(r => compatible.Any(c => c.Id == r.Item.Id));
        }

        if (!string.IsNullOrWhiteSpace(category))
        {
            var parsed = EnumParsing.ParseOrThrow<InventoryCategory>(category, nameof(category));
            joined = joined.Where(r => r.Item.Category == parsed);
        }

        if (onlyLow)
        {
            joined = joined.Where(r => r.Quantity < 0 || (r.Item.MinimumStock > 0 && r.Quantity <= r.Item.MinimumStock));
        }

        return await joined
            .OrderBy(r => r.Item.Name)
            .ThenBy(r => r.Location.Zone != null ? r.Location.Zone.Name : r.Location.Name)
            .Select(r => new StockRowDto
            {
                ItemId = r.Item.Id,
                ItemName = r.Item.Name,
                Category = r.Item.Category.ToString(),
                LocationId = r.Location.Id,
                LocationName = r.Location.Zone != null ? r.Location.Zone.Name : (r.Location.Name ?? "Bodega principal"),
                Quantity = r.Quantity,
                GramsPerBag = r.Item.GramsPerBag,
                MinimumStock = r.Item.MinimumStock,
                IsLow = r.Quantity < 0 || (r.Item.MinimumStock > 0 && r.Quantity <= r.Item.MinimumStock)
            })
            .ToOffsetPageAsync(page, pageSize, cancellationToken);
    }

    public async Task<PagedResult<InventoryMovementDto>> ListMovementsAsync(
        Guid? locationId, Guid? itemId, string? cursor, int? pageSize, CancellationToken cancellationToken = default,
        string? search = null, IReadOnlyCollection<Guid>? locationScope = null, bool? consumption = null)
    {
        var movements = _db.InventoryMovements.AsQueryable();
        if (locationScope != null) movements = movements.Where(m => locationScope.Contains(m.InventoryLocationId));
        if (consumption == true) movements = movements.Where(m => m.Type == InventoryMovementType.Consumo);
        if (consumption == false) movements = movements.Where(m => m.Type != InventoryMovementType.Consumo);
        if (!string.IsNullOrWhiteSpace(search))
        {
            var term = search.Trim().ToLower();
            movements = movements.Where(m => m.InventoryItem.Name.ToLower().Contains(term));
        }

        var query = MovementProjection(movements);

        if (locationId.HasValue) query = query.Where(m => m.LocationId == locationId.Value);
        if (itemId.HasValue) query = query.Where(m => m.ItemId == itemId.Value);

        var position = PageCursor.Decode(cursor);
        if (position is not null)
        {
            var (ts, lastId) = position.Value;
            query = query.Where(m => m.OccurredAt < ts || (m.OccurredAt == ts && m.Id.CompareTo(lastId) < 0));
        }

        var page = await query
            .OrderByDescending(m => m.OccurredAt).ThenByDescending(m => m.Id)
            .ToCursorPageAsync(pageSize, last => PageCursor.Encode(last.OccurredAt, last.Id), cancellationToken);
        await _db.FillMovementDetailsAsync(page.Items, cancellationToken);
        return page;
    }

    public async Task<InventoryMovementDto> RegisterEntryAsync(RegisterEntryRequest request, Guid userId, CancellationToken cancellationToken = default)
    {
        var gramsPerBag = await EnsureItemAvailableAsync(request.ItemId, cancellationToken);
        await EnsureLocationExistsAsync(request.LocationId, cancellationToken);

        // Revelador: la compra se captura en bolsas y el saldo vive en gramos.
        var delta = request.Quantity;
        var notes = request.Notes;
        if (gramsPerBag.HasValue)
        {
            if (request.Quantity > MaxBagsPerEntry)
            {
                throw new ConflictException($"Una entrada de revelador admite hasta {MaxBagsPerEntry} bolsas.");
            }

            delta = checked(request.Quantity * gramsPerBag.Value);
            var detail = $"{request.Quantity} bolsa(s) de {gramsPerBag.Value} g = {delta} g";
            notes = string.IsNullOrWhiteSpace(notes) ? detail : $"{detail}. {notes.Trim()}";
        }

        var movement = NewMovement(request.ItemId, request.LocationId, InventoryMovementType.Entrada, delta, notes, userId, null);
        _db.InventoryMovements.Add(movement);
        await _db.SaveChangesAsync(cancellationToken);

        return await GetMovementAsync(movement.Id, cancellationToken);
    }

    public async Task<IReadOnlyList<InventoryMovementDto>> TransferAsync(TransferRequest request, Guid userId, CancellationToken cancellationToken = default)
    {
        foreach (var line in request.Items)
        {
            await EnsureItemAvailableAsync(line.ItemId, cancellationToken);
        }

        await EnsureLocationExistsAsync(request.FromLocationId, cancellationToken);
        await EnsureLocationExistsAsync(request.ToLocationId, cancellationToken);

        var ids = request.Items.Select(l => l.ItemId).ToList();
        var names = await _db.InventoryItems.Where(i => ids.Contains(i.Id)).ToDictionaryAsync(i => i.Id, i => i.Name, cancellationToken);

        // Un TransferId por ítem (empareja su salida con su entrada). Fuera de la operación: estables entre
        // reintentos, y es lo que usa verifySucceeded para saber si un commit en duda ya se aplicó.
        var lines = request.Items.Select(l => (l.ItemId, l.Quantity, TransferId: Guid.NewGuid())).ToList();
        var transferIds = lines.Select(l => (Guid?)l.TransferId).ToList();

        // Lectura de saldos + chequeo + inserción, en exclusiva sobre cada (ítem, origen) (AUDIT.md H-17). Todo va en
        // el mismo SaveChanges: o sale el envío completo o no sale nada.
        await _stockLock.RunInStockTransactionAsync(
            async ct =>
            {
                await _stockLock.LockAsync(ids.Select(id => (id, request.FromLocationId)), ct);

                var shortages = new List<string>();
                foreach (var line in lines)
                {
                    var available = await BalanceAsync(request.FromLocationId, line.ItemId, ct);
                    if (available < line.Quantity)
                    {
                        shortages.Add($"{names[line.ItemId]} (hay {available}, quieres enviar {line.Quantity})");
                    }
                }

                if (shortages.Count > 0)
                {
                    throw new ConflictException($"Saldo insuficiente en el origen: {string.Join("; ", shortages)}.");
                }

                foreach (var line in lines)
                {
                    _db.InventoryMovements.AddRange(
                        NewMovement(line.ItemId, request.FromLocationId, InventoryMovementType.TraspasoSalida, -line.Quantity, request.Notes, userId, line.TransferId),
                        NewMovement(line.ItemId, request.ToLocationId, InventoryMovementType.TraspasoEntrada, line.Quantity, request.Notes, userId, line.TransferId));
                }

                await _db.SaveChangesAsync(ct);
            },
            ct => _db.InventoryMovements.AnyAsync(m => transferIds.Contains(m.TransferId), ct),
            cancellationToken);

        return await MovementProjection(_db.InventoryMovements.Where(m => transferIds.Contains(m.TransferId)))
            .OrderBy(m => m.Delta)
            .ToListAsync(cancellationToken);
    }

    public async Task<InventoryMovementDto> AdjustAsync(AdjustStockRequest request, Guid userId, CancellationToken cancellationToken = default)
    {
        if (!await _db.InventoryItems.AnyAsync(i => i.Id == request.ItemId, cancellationToken))
        {
            throw new NotFoundException(nameof(InventoryItem), request.ItemId);
        }

        await EnsureLocationExistsAsync(request.LocationId, cancellationToken);

        var movement = NewMovement(request.ItemId, request.LocationId, InventoryMovementType.Ajuste, request.Delta, request.Notes, userId, null);
        if (request.Delta >= 0)
        {
            _db.InventoryMovements.Add(movement);
            await _db.SaveChangesAsync(cancellationToken);
        }
        else
        {
            // Un ajuste que resta no puede dejar el saldo por debajo de cero (AUDIT.md H-41): misma exclusividad
            // por (ítem, ubicación) que el traspaso, para que dos restas simultáneas no se salten el chequeo.
            await _stockLock.RunInStockTransactionAsync(
                async ct =>
                {
                    await _stockLock.LockAsync(new[] { (request.ItemId, request.LocationId) }, ct);
                    var available = await BalanceAsync(request.LocationId, request.ItemId, ct);
                    if (available + request.Delta < 0)
                    {
                        throw new ConflictException($"Saldo insuficiente: hay {available} y el ajuste resta {-request.Delta}. El inventario no puede quedar en negativo.");
                    }

                    _db.InventoryMovements.Add(movement);
                    await _db.SaveChangesAsync(ct);
                },
                ct => _db.InventoryMovements.AnyAsync(m => m.Id == movement.Id, ct),
                cancellationToken);
        }

        return await GetMovementAsync(movement.Id, cancellationToken);
    }

    // ── Auxiliares ───────────────────────────────────────────────────────────────────────────────

    private static InventoryMovement NewMovement(
        Guid itemId, Guid locationId, InventoryMovementType type, int delta, string? notes, Guid userId, Guid? transferId) => new()
    {
        InventoryItemId = itemId,
        InventoryLocationId = locationId,
        Type = type,
        Delta = delta,
        Notes = string.IsNullOrWhiteSpace(notes) ? null : notes.Trim(),
        CreatedByUserId = userId,
        TransferId = transferId
    };

    private async Task<int> BalanceAsync(Guid locationId, Guid itemId, CancellationToken cancellationToken) =>
        await _db.InventoryMovements
            .Where(m => m.InventoryLocationId == locationId && m.InventoryItemId == itemId)
            .SumAsync(m => m.Delta, cancellationToken);

    // Devuelve los gramos por bolsa del ítem (solo Revelador) para que la entrada convierta bolsas a gramos.
    private async Task<int?> EnsureItemAvailableAsync(Guid itemId, CancellationToken cancellationToken)
    {
        var item = await _db.InventoryItems.Where(i => i.Id == itemId).Select(i => new { i.IsActive, i.GramsPerBag }).FirstOrDefaultAsync(cancellationToken)
            ?? throw new NotFoundException(nameof(InventoryItem), itemId);

        if (!item.IsActive)
        {
            throw new ConflictException("El ítem está desactivado: reactívalo para registrar movimientos.");
        }

        return item.GramsPerBag;
    }

    // Revelador: unidad fija en gramos y tamaño de bolsa obligatorio; el resto de categorías no lleva bolsa.
    private static void ApplyRevealerRules(InventoryItem item)
    {
        if (item.Category == InventoryCategory.Revelador)
        {
            if (item.GramsPerBag is null or < 1)
            {
                throw new ConflictException("Un revelador necesita los gramos que trae cada bolsa.");
            }

            item.Unit = "g";
        }
        else
        {
            item.GramsPerBag = null;
        }
    }

    private async Task<bool> HasHistoryAsync(Guid itemId, CancellationToken cancellationToken) =>
        await _db.InventoryMovements.AnyAsync(m => m.InventoryItemId == itemId, cancellationToken)
        || await _db.BrandBaseItems.AnyAsync(b => b.InventoryItemId == itemId, cancellationToken)
        || await _db.ModelBaseItems.AnyAsync(m => m.InventoryItemId == itemId, cancellationToken);

    private async Task EnsureLocationExistsAsync(Guid locationId, CancellationToken cancellationToken)
    {
        if (!await _db.InventoryLocations.AnyAsync(l => l.Id == locationId, cancellationToken))
        {
            throw new NotFoundException(nameof(InventoryLocation), locationId);
        }
    }

    private async Task EnsureNameAvailableAsync(string name, Guid? exceptId, CancellationToken cancellationToken)
    {
        var lower = name.ToLower();
        if (await _db.InventoryItems.AnyAsync(i => i.Name.ToLower() == lower && i.Id != exceptId, cancellationToken))
        {
            throw new ConflictException($"Ya existe un ítem llamado '{name}'.");
        }
    }

    private async Task<InventoryMovementDto> GetMovementAsync(Guid id, CancellationToken cancellationToken) =>
        await MovementProjection(_db.InventoryMovements.Where(m => m.Id == id)).FirstAsync(cancellationToken);

    private IQueryable<InventoryMovementDto> MovementProjection(IQueryable<InventoryMovement> query) =>
        query.Select(m => new InventoryMovementDto
        {
            Id = m.Id,
            ItemId = m.InventoryItemId,
            ItemName = m.InventoryItem.Name,
            LocationId = m.InventoryLocationId,
            LocationName = m.InventoryLocation.Zone != null ? m.InventoryLocation.Zone.Name : (m.InventoryLocation.Name ?? "Bodega principal"),
            Type = m.Type.ToString(),
            Delta = m.Delta,
            GramsPerBag = m.InventoryItem.GramsPerBag,
            Notes = m.Notes,
            CreatedByUserName = _db.Users.Where(u => u.Id == m.CreatedByUserId).Select(u => u.FullName).FirstOrDefault(),
            OccurredAt = m.OccurredAt
        });

    private static InventoryItemDto ToDto(InventoryItem i) => new()
    {
        Id = i.Id, Name = i.Name, Category = i.Category.ToString(), Unit = i.Unit, GramsPerBag = i.GramsPerBag,
        UnitCost = i.UnitCost, MinimumStock = i.MinimumStock, IsActive = i.IsActive, IsUniversal = i.IsUniversal
    };

    public async Task<IReadOnlyList<CompatibilityModelDto>> ListCompatibilityModelsAsync(CancellationToken cancellationToken = default) =>
        await _db.AssetModels
            .OrderBy(m => m.AssetBrand.Name).ThenBy(m => m.Name)
            .Select(m => new CompatibilityModelDto { Id = m.Id, Name = m.Name, BrandId = m.AssetBrandId, BrandName = m.AssetBrand.Name })
            .ToListAsync(cancellationToken);

    // Deja la lista de modelos del ítem igual a la pedida, sin guardar (lo hace quien llama). Un ítem universal no
    // conserva lista; modelIds null = no tocarla.
    private async Task PrepareCompatibilityAsync(InventoryItem item, List<Guid>? modelIds, CancellationToken cancellationToken)
    {
        if (modelIds is null && !item.IsUniversal)
        {
            return;
        }

        var wanted = item.IsUniversal ? new HashSet<Guid>() : modelIds!.ToHashSet();
        if (wanted.Count > 0 && await _db.AssetModels.CountAsync(m => wanted.Contains(m.Id), cancellationToken) != wanted.Count)
        {
            throw new ConflictException("Alguno de los modelos elegidos ya no existe. Actualiza la lista e inténtalo de nuevo.");
        }

        var current = await _db.InventoryItemModels.Where(l => l.InventoryItemId == item.Id).ToListAsync(cancellationToken);
        _db.InventoryItemModels.RemoveRange(current.Where(l => !wanted.Contains(l.AssetModelId)));
        _db.InventoryItemModels.AddRange(wanted
            .Where(id => current.All(l => l.AssetModelId != id))
            .Select(id => new InventoryItemModel { InventoryItemId = item.Id, AssetModelId = id }));
    }

    private async Task<InventoryItemDto> WithCompatibilityAsync(InventoryItem item, CancellationToken cancellationToken)
    {
        var dto = ToDto(item);
        await FillCompatibilityAsync(new[] { dto }, cancellationToken);
        return dto;
    }

    private async Task FillCompatibilityAsync(IReadOnlyList<InventoryItemDto> items, CancellationToken cancellationToken)
    {
        if (items.Count == 0)
        {
            return;
        }

        var ids = items.Select(i => i.Id).ToList();
        var links = await _db.InventoryItemModels
            .Where(l => ids.Contains(l.InventoryItemId))
            .Select(l => new { l.InventoryItemId, l.AssetModelId })
            .ToListAsync(cancellationToken);
        var inKit = (await _db.BrandBaseItems.Where(b => ids.Contains(b.InventoryItemId)).Select(b => b.InventoryItemId).ToListAsync(cancellationToken))
            .Concat(await _db.ModelBaseItems.Where(m => !m.Excluded && ids.Contains(m.InventoryItemId)).Select(m => m.InventoryItemId).ToListAsync(cancellationToken))
            .ToHashSet();

        foreach (var item in items)
        {
            item.CompatibleModelIds = links.Where(l => l.InventoryItemId == item.Id).Select(l => l.AssetModelId).ToList();
            item.NeedsCompatibility = !item.IsUniversal && item.CompatibleModelIds.Count == 0 && !inKit.Contains(item.Id);
        }
    }
}
