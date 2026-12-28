using Toner.Application.Common.Exceptions;
using Toner.Application.Inventory;
using Toner.Application.Inventory.Dtos;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Inventory;

// Filtro por modelo de equipo en catálogo y existencias: misma regla de compatibilidad que el consumo en visita.
public class InventoryModelFilterTests
{
    private sealed record Setup(string DbName, Guid ModelId, Guid OtherModelId);

    private static readonly string[] Expected = { "Kit de marca", "Kit del modelo", "Marcado", "Universal" };

    private static InventoryService Service(Infrastructure.Persistence.TonerDbContext db) =>
        new(db, new PassThroughStockLock(), new BaseKitService(db));

    private static async Task<Setup> SeedAsync()
    {
        var dbName = Guid.NewGuid().ToString();
        using var db = TonerTestDb.CreateContext(dbName);
        var brand = TestEntities.AssetBrand("Ricoh");
        var model = TestEntities.AssetModel(brand);
        var other = TestEntities.AssetModel(brand);
        other.Name = "Otro modelo";
        var main = new InventoryLocation { Kind = InventoryLocationKind.Principal, Name = "Bodega principal" };
        InventoryItem Item(string name, bool universal = false) =>
            new() { Name = name, Category = InventoryCategory.Repuesto, IsUniversal = universal };
        var universal = Item("Universal", universal: true);
        var marked = Item("Marcado");
        var inBrandKit = Item("Kit de marca");
        var excluded = Item("Kit excluido");
        var onlyModel = Item("Kit del modelo");
        var foreign = Item("Ajeno");
        db.AddRange(brand, model, other, main, universal, marked, inBrandKit, excluded, onlyModel, foreign);
        db.AddRange(
            new InventoryItemModel { InventoryItemId = marked.Id, AssetModelId = model.Id },
            new InventoryItemModel { InventoryItemId = foreign.Id, AssetModelId = other.Id },
            new BrandBaseItem { AssetBrandId = brand.Id, InventoryItemId = inBrandKit.Id, GroupName = "Unidad" },
            new BrandBaseItem { AssetBrandId = brand.Id, InventoryItemId = excluded.Id, GroupName = "Unidad" },
            new ModelBaseItem { AssetModelId = model.Id, InventoryItemId = excluded.Id, Excluded = true },
            new ModelBaseItem { AssetModelId = model.Id, InventoryItemId = onlyModel.Id, GroupName = "Unidad" });
        await db.SaveChangesAsync();

        foreach (var item in new[] { universal, marked, inBrandKit, excluded, onlyModel, foreign })
        {
            await Service(db).RegisterEntryAsync(new RegisterEntryRequest { LocationId = main.Id, ItemId = item.Id, Quantity = 1 }, Guid.NewGuid());
        }

        return new Setup(dbName, model.Id, other.Id);
    }

    [Fact]
    public async Task Catalogo_FiltradoPorModelo_SoloDevuelveLosCompatibles_Paginado()
    {
        var s = await SeedAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = Service(db);

        var all = await service.ListItemsAsync(null, null, false, null, null, s.ModelId);
        Assert.Equal(Expected, all.Items.Select(i => i.Name));

        var first = await service.ListItemsAsync(null, null, false, 1, 3, s.ModelId);
        var second = await service.ListItemsAsync(null, null, false, 2, 3, s.ModelId);
        Assert.Equal(Expected, first.Items.Concat(second.Items).Select(i => i.Name));
    }

    [Fact]
    public async Task Existencias_FiltradasPorModelo_SoloDevuelvenLosCompatibles()
    {
        var s = await SeedAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);

        var stock = await Service(db).ListStockAsync(null, null, null, false, null, null, s.ModelId);

        Assert.Equal(Expected, stock.Items.Select(r => r.ItemName));
    }

    [Fact]
    public async Task OtroModelo_NoHeredaLosAjustesDelPrimero()
    {
        var s = await SeedAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);

        var items = await Service(db).ListItemsAsync(null, null, false, null, null, s.OtherModelId);

        Assert.Equal(new[] { "Ajeno", "Kit de marca", "Kit excluido", "Universal" }, items.Items.Select(i => i.Name));
    }

    [Fact]
    public async Task ModeloInexistente_SeRechaza()
    {
        var s = await SeedAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);

        await Assert.ThrowsAsync<NotFoundException>(() => Service(db).ListItemsAsync(null, null, false, null, null, Guid.NewGuid()));
        await Assert.ThrowsAsync<NotFoundException>(() => Service(db).ListStockAsync(null, null, null, false, null, null, Guid.NewGuid()));
    }
}
