using Toner.Application.Inventory;
using Toner.Application.Inventory.Dtos;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Inventory;

// Los movimientos cuentan a dónde fue cada pieza y se pueden buscar (igual que las existencias) por nombre del ítem.
public class MovementDetailsTests
{
    private static InventoryService Service(Infrastructure.Persistence.TonerDbContext db) =>
        new(db, new PassThroughStockLock(), new BaseKitService(db));

    [Fact]
    public async Task Listado_DiceElDestino_YFiltraPorNombre()
    {
        using var db = TonerTestDb.CreateContext(Guid.NewGuid().ToString());
        var client = TestEntities.Client("Acme");
        var city = TestEntities.City();
        var site = TestEntities.ClientLocation(client, city, "Norte");
        var role = TestEntities.Role("Coordinador");
        var reporter = TestEntities.User(role);
        var ticket = TestEntities.ServiceTicket(site, reporter);
        ticket.ClientId = client.Id;
        ticket.ExternalAssetBrand = "Epson";
        ticket.ExternalAssetModel = "L3250";
        var main = new InventoryLocation { Kind = InventoryLocationKind.Principal, Name = "Bodega principal" };
        var other = new InventoryLocation { Kind = InventoryLocationKind.Zona, Name = "Zona Sur" };
        var toner = new InventoryItem { Name = "Tóner negro", Category = InventoryCategory.Toner };
        var fuser = new InventoryItem { Name = "Fusor", Category = InventoryCategory.Repuesto };
        db.AddRange(client, city, site, role, reporter, ticket, main, other, toner, fuser);
        await db.SaveChangesAsync();

        var service = Service(db);
        await service.RegisterEntryAsync(new RegisterEntryRequest { LocationId = main.Id, ItemId = toner.Id, Quantity = 5 }, reporter.Id);
        await service.RegisterEntryAsync(new RegisterEntryRequest { LocationId = main.Id, ItemId = fuser.Id, Quantity = 5 }, reporter.Id);
        await service.TransferAsync(new TransferRequest { FromLocationId = main.Id, ToLocationId = other.Id, Items = { new TransferLine { ItemId = fuser.Id, Quantity = 1 } } }, reporter.Id);
        db.Add(new InventoryMovement
        {
            InventoryItemId = toner.Id,
            InventoryLocationId = main.Id,
            Type = InventoryMovementType.Consumo,
            Delta = -1,
            ClientId = client.Id,
            ServiceTicketId = ticket.Id,
            CounterValue = 12345,
            CreatedByUserId = reporter.Id
        });
        await db.SaveChangesAsync();

        var tonerMovements = await service.ListMovementsAsync(null, null, null, null, search: "tóner");
        Assert.All(tonerMovements.Items, m => Assert.Equal("Tóner negro", m.ItemName));
        var consumption = Assert.Single(tonerMovements.Items, m => m.Type == "Consumo");
        Assert.Equal("Entregado por Usuario Test a Acme – Norte\nEpson L3250 (sin catalogar) · Contador 12.345", consumption.Detail);

        var fuserMovements = await service.ListMovementsAsync(null, null, null, null, search: "FUS");
        Assert.Equal("Enviado a Zona Sur", fuserMovements.Items.Single(m => m.Type == "TraspasoSalida").Detail);
        Assert.Equal("Recibido de Bodega principal", fuserMovements.Items.Single(m => m.Type == "TraspasoEntrada").Detail);

        var stock = await service.ListStockAsync(null, null, null, false, null, null, search: "fus");
        Assert.All(stock.Items, r => Assert.Equal("Fusor", r.ItemName));
        Assert.Equal(2, stock.Items.Count);
    }
}
