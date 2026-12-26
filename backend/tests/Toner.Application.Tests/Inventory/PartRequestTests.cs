using Microsoft.EntityFrameworkCore;
using Toner.Application.Assets;
using Toner.Application.Common.Exceptions;
using Toner.Application.Inventory;
using Toner.Application.Inventory.Dtos;
using Toner.Application.Maintenance;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Inventory;

public class PartRequestTests
{
    private sealed record Scenario(string DbName, Guid TechnicianUserId, Guid ZoneLocationId, Guid AssetId, Guid TonerId, Guid OtherLocationId);

    private static async Task<Scenario> SeedAsync(int minimum, int stock)
    {
        var dbName = Guid.NewGuid().ToString();
        using var db = TonerTestDb.CreateContext(dbName);
        var zone = new Zone { Name = "Sur" };
        var zoneLocation = new InventoryLocation { Kind = InventoryLocationKind.Zona, Zone = zone };
        var otherZone = new Zone { Name = "Norte" };
        var otherLocation = new InventoryLocation { Kind = InventoryLocationKind.Zona, Zone = otherZone };
        var main = new InventoryLocation { Kind = InventoryLocationKind.Principal, Name = "Bodega principal" };
        var city = TestEntities.City();
        city.ZoneId = zone.Id;
        var client = TestEntities.Client();
        var location = TestEntities.ClientLocation(client, city);
        var brand = TestEntities.AssetBrand("Ricoh");
        var model = TestEntities.AssetModel(brand);
        var asset = TestEntities.Asset(model, AssetLifecycleStatus.Instalado, location.Id);
        var role = TestEntities.Role(Toner.Domain.Common.RoleNames.Tecnico);
        var user = TestEntities.User(role);
        var technician = TestEntities.Technician(user, isActive: true, status: TechnicianStatus.Disponible);
        var toner = new InventoryItem { Name = "Tóner negro", Category = InventoryCategory.Toner, MinimumStock = minimum, IsUniversal = true };
        db.AddRange(zone, zoneLocation, otherZone, otherLocation, main, city, client, location, brand, model, asset, role, user, technician, toner);
        if (stock > 0)
        {
            db.Add(new InventoryMovement { InventoryItemId = toner.Id, InventoryLocationId = zoneLocation.Id, Type = InventoryMovementType.Entrada, Delta = stock });
        }

        db.Add(new TechnicianZone { TechnicianId = technician.Id, ZoneId = zone.Id });
        await db.SaveChangesAsync();
        return new Scenario(dbName, user.Id, zoneLocation.Id, asset.Id, toner.Id, otherLocation.Id);
    }

    private static InventoryConsumptionService Service(Toner.Infrastructure.Persistence.TonerDbContext db) =>
        new(db, new BaseKitService(db), new PassThroughStockLock(), new MeterReadingRecorder(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db)));

    private static CreatePartRequest Request(Scenario s) => new() { ItemId = s.TonerId, AssetId = s.AssetId };

    private static async Task<PartOptionDto> OptionAsync(Scenario s)
    {
        using var db = TonerTestDb.CreateContext(s.DbName);
        var page = await Service(db).SearchPartsAsync(s.AssetId, null, null, null, requesterUserId: s.TechnicianUserId);
        return Assert.Single(page.Items);
    }

    [Theory]
    [InlineData(10, 9, true)]
    [InlineData(10, 10, true)]
    [InlineData(10, 11, false)]
    [InlineData(0, 0, false)]
    public async Task SoloSePuedePedir_PorDebajoDelMinimo(int minimum, int stock, bool expected)
    {
        var s = await SeedAsync(minimum, stock);
        Assert.Equal(expected, (await OptionAsync(s)).CanRequest);

        using var db = TonerTestDb.CreateContext(s.DbName);
        if (expected)
        {
            await Service(db).RequestPartAsync(Request(s), s.TechnicianUserId);
        }
        else
        {
            await Assert.ThrowsAsync<ConflictException>(() => Service(db).RequestPartAsync(Request(s), s.TechnicianUserId));
        }
    }

    [Fact]
    public async Task PedirDosVeces_NoDuplica_YAlAtenderloSalDeLaListaYSePuedeVolverAPedir()
    {
        var s = await SeedAsync(minimum: 4, stock: 0);
        using var db = TonerTestDb.CreateContext(s.DbName);
        var first = await Service(db).RequestPartAsync(Request(s), s.TechnicianUserId);
        var second = await Service(db).RequestPartAsync(Request(s), s.TechnicianUserId);

        Assert.Equal(first.Id, second.Id);
        Assert.Equal("Tóner negro", first.ItemName);
        Assert.Single((await Service(db).ListOpenPartRequestsAsync(null, null)).Items);
        var option = await OptionAsync(s);
        Assert.True(option.Requested);
        Assert.False(option.CanRequest);

        await Service(db).AttendPartRequestAsync(first.Id, Guid.NewGuid());

        Assert.Empty((await Service(db).ListOpenPartRequestsAsync(null, null)).Items);
        Assert.True((await OptionAsync(s)).CanRequest);
    }

    [Theory]
    [InlineData(false, false, false)]
    [InlineData(true, false, true)]
    [InlineData(false, true, true)]
    public async Task EnEquipoCatalogado_SoloSeOfreceLoCompatible(bool universal, bool linkedToModel, bool expected)
    {
        var s = await SeedAsync(minimum: 4, stock: 5);
        using var db = TonerTestDb.CreateContext(s.DbName);
        var item = await db.InventoryItems.SingleAsync(i => i.Id == s.TonerId);
        item.IsUniversal = universal;
        if (linkedToModel)
        {
            var modelId = await db.Assets.Where(a => a.Id == s.AssetId).Select(a => a.AssetModelId).SingleAsync();
            db.InventoryItemModels.Add(new InventoryItemModel { InventoryItemId = item.Id, AssetModelId = modelId });
        }

        await db.SaveChangesAsync();

        var withAsset = await Service(db).SearchPartsAsync(s.AssetId, null, null, null);
        var withoutAsset = await Service(db).SearchPartsAsync(null, null, null, null);

        Assert.Equal(expected, withAsset.Items.Any(i => i.ItemId == s.TonerId));
        Assert.Contains(withoutAsset.Items, i => i.ItemId == s.TonerId);
    }

    [Fact]
    public async Task DesdeLaBodegaDeSuZona_SePuedePedir_YDeOtraZonaNo()
    {
        var s = await SeedAsync(minimum: 4, stock: 2);
        using var db = TonerTestDb.CreateContext(s.DbName);

        await Assert.ThrowsAsync<ForbiddenException>(() =>
            Service(db).RequestPartAsync(new CreatePartRequest { ItemId = s.TonerId, InventoryLocationId = s.OtherLocationId }, s.TechnicianUserId));

        var ok = await Service(db).RequestPartAsync(new CreatePartRequest { ItemId = s.TonerId, InventoryLocationId = s.ZoneLocationId }, s.TechnicianUserId);
        Assert.Equal(2, ok.StockAtRequest);
    }
}
