using Toner.Application.Common.Exceptions;
using Toner.Application.Inventory;
using Toner.Application.Inventory.Dtos;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Inventory;

// El técnico solo ve las bodegas de sus zonas: la base de datos no lo acota, lo hace el servicio.
public class MyZoneInventoryTests
{
    [Fact]
    public async Task Tecnico_SoloVeLoDeSusZonas()
    {
        using var db = TonerTestDb.CreateContext(Guid.NewGuid().ToString());
        var role = TestEntities.Role("Tecnico");
        var user = TestEntities.User(role);
        var technician = TestEntities.Technician(user);
        var city = TestEntities.City("Pitalito", "Huila");
        var coverage = TestEntities.Coverage(technician, city);
        var main = new InventoryLocation { Kind = InventoryLocationKind.Principal, Name = "Bodega principal" };
        var mine = new InventoryLocation { Kind = InventoryLocationKind.Zona, ZoneId = coverage.ZoneId };
        var foreignZone = new Zone { Name = "Otra zona" };
        var foreign = new InventoryLocation { Kind = InventoryLocationKind.Zona, ZoneId = foreignZone.Id };
        var fuser = new InventoryItem { Name = "Fusor", Category = InventoryCategory.Repuesto };
        db.AddRange(role, user, technician, city, coverage, foreignZone, main, mine, foreign, fuser);
        await db.SaveChangesAsync();

        var service = new InventoryService(db, new PassThroughStockLock(), new BaseKitService(db));
        await service.RegisterEntryAsync(new RegisterEntryRequest { LocationId = main.Id, ItemId = fuser.Id, Quantity = 10 }, user.Id);
        foreach (var target in new[] { mine, foreign })
        {
            await service.TransferAsync(new TransferRequest { FromLocationId = main.Id, ToLocationId = target.Id, Items = { new TransferLine { ItemId = fuser.Id, Quantity = 3 } } }, user.Id);
        }

        db.Add(new InventoryMovement { InventoryItemId = fuser.Id, InventoryLocationId = mine.Id, Type = InventoryMovementType.Consumo, Delta = -1 });
        await db.SaveChangesAsync();

        Assert.Equal(mine.Id, Assert.Single(await service.ListMyZoneLocationsAsync(user.Id)).Id);
        var stock = Assert.Single((await service.ListMyZoneStockAsync(user.Id, null, null, null, null)).Items);
        Assert.Equal((mine.Id, 2), (stock.LocationId, stock.Quantity));

        var received = Assert.Single((await service.ListMyZoneMovementsAsync(user.Id, null, false, null, null, null)).Items);
        Assert.Equal("Recibido de Bodega principal", received.Detail);
        Assert.Equal(user.FullName, received.CreatedByUserName);
        var used = Assert.Single((await service.ListMyZoneMovementsAsync(user.Id, mine.Id, true, null, null, null)).Items);
        Assert.Equal("Consumo", used.Type);

        await Assert.ThrowsAsync<ForbiddenException>(() => service.ListMyZoneStockAsync(user.Id, foreign.Id, null, null, null));
        await Assert.ThrowsAsync<ForbiddenException>(() => service.ListMyZoneMovementsAsync(user.Id, main.Id, true, null, null, null));
        await Assert.ThrowsAsync<ForbiddenException>(() => service.ListMyZoneLocationsAsync(Guid.NewGuid()));
    }
}
