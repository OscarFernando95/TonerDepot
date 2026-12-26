using Microsoft.EntityFrameworkCore;
using Toner.Application.Assets.Dtos;
using Toner.Application.Assets;
using Toner.Application.Common;
using Toner.Application.Maintenance;
using Toner.Application.Tests.TestSupport;
using Toner.Application.Tickets;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Technicians;

// "Mis máquinas" del técnico: las que tiene vinculadas, con su último tóner, y los tickets pendientes de ellas.
public class TechnicianMachinesTests
{
    private sealed record Setup(string DbName, Guid TechnicianId, Guid UserId, Guid OtherTechnicianId, Guid MyAssetId, Guid OtherAssetId, Guid LocationId, Guid ClientId, Guid ReporterId, Guid TonerId, Guid LocationInvId);

    private static async Task<Setup> SeedAsync()
    {
        var dbName = Guid.NewGuid().ToString();
        using var db = TonerTestDb.CreateContext(dbName);
        var city = TestEntities.City();
        var client = TestEntities.Client();
        var location = TestEntities.ClientLocation(client, city);
        var brand = TestEntities.AssetBrand("Ricoh");
        var model = TestEntities.AssetModel(brand);
        var mine = TestEntities.Asset(model, AssetLifecycleStatus.Instalado, location.Id);
        mine.ClientId = client.Id;
        var other = TestEntities.Asset(model, AssetLifecycleStatus.Instalado, location.Id);
        other.ClientId = client.Id;
        var clientRole = TestEntities.Role(RoleNames.Cliente);
        var reporter = TestEntities.User(clientRole);
        var techRole = TestEntities.Role(RoleNames.Tecnico);
        var techUser = TestEntities.User(techRole);
        var otherUser = TestEntities.User(techRole);
        var tech = TestEntities.Technician(techUser, isActive: true, status: TechnicianStatus.Disponible);
        var otherTech = TestEntities.Technician(otherUser, isActive: true, status: TechnicianStatus.Disponible);
        var toner = new InventoryItem { Name = "Tóner negro", Category = InventoryCategory.Toner };
        var inv = new InventoryLocation { Kind = InventoryLocationKind.Principal, Name = "Bodega" };
        db.AddRange(city, client, location, brand, model, mine, other, clientRole, reporter, techRole, techUser, otherUser, tech, otherTech, toner, inv);
        db.Add(new TechnicianAsset { TechnicianId = tech.Id, AssetId = mine.Id });
        await db.SaveChangesAsync();
        return new Setup(dbName, tech.Id, techUser.Id, otherTech.Id, mine.Id, other.Id, location.Id, client.Id, reporter.Id, toner.Id, inv.Id);
    }

    private static async Task<Guid> AddTicketAsync(Setup s, Guid assetId, Guid? technicianId, ServiceTicketStatus status)
    {
        using var db = TonerTestDb.CreateContext(s.DbName);
        var ticket = new ServiceTicket
        {
            ClientLocationId = s.LocationId, ClientId = s.ClientId, AssetId = assetId, ReportedByUserId = s.ReporterId,
            Description = "Falla", Status = status, Priority = ServiceTicketPriority.Media, TechnicianId = technicianId
        };
        db.Add(ticket);
        await db.SaveChangesAsync();
        return ticket.Id;
    }

    [Fact]
    public async Task TicketsDeMisMaquinas_SonLosPendientesDeLasVinculadas_QueNoAtiendoYo()
    {
        var s = await SeedAsync();
        var unassigned = await AddTicketAsync(s, s.MyAssetId, null, ServiceTicketStatus.SinAsignar);
        var elsewhere = await AddTicketAsync(s, s.MyAssetId, s.OtherTechnicianId, ServiceTicketStatus.Asignado);
        await AddTicketAsync(s, s.MyAssetId, s.TechnicianId, ServiceTicketStatus.Asignado);          // es mío: ya está en Mis tickets
        await AddTicketAsync(s, s.MyAssetId, s.OtherTechnicianId, ServiceTicketStatus.Resuelto);     // ya resuelto
        await AddTicketAsync(s, s.MyAssetId, null, ServiceTicketStatus.Cancelado);
        await AddTicketAsync(s, s.OtherAssetId, s.OtherTechnicianId, ServiceTicketStatus.Asignado);  // máquina que no es mía

        using var db = TonerTestDb.CreateContext(s.DbName);
        var page = await new ServiceTicketService(db, TestAssignment.Create(db)).ListForLinkedMachinesAsync(s.TechnicianId, null, null);

        Assert.Equivalent(new[] { unassigned, elsewhere }, page.Items.Select(t => t.Id), strict: true);
    }

    [Fact]
    public async Task ListaDeMaquinas_TraeElUltimoToner_ConSuContador_YLasUnidadesDe90Dias()
    {
        var s = await SeedAsync();
        using (var arrange = TonerTestDb.CreateContext(s.DbName))
        {
            InventoryMovement M(int daysAgo, int qty, long counter, bool? delivered = null) => new()
            {
                InventoryItemId = s.TonerId, InventoryLocationId = s.LocationInvId, Type = InventoryMovementType.Consumo, Delta = -qty,
                AssetId = s.MyAssetId, ClientId = s.ClientId, OccurredAt = DateTime.UtcNow.AddDays(-daysAgo), CounterValue = counter,
                DeliveredToUser = delivered
            };
            arrange.InventoryMovements.AddRange(M(200, 1, 1000, false), M(60, 2, 5000, false), M(10, 1, 9000, true));
            await arrange.SaveChangesAsync();
        }

        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = new AssetService(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db));
        var tech = new RequestingUser(s.UserId, RoleNames.Tecnico, null, s.TechnicianId);

        var row = Assert.Single((await service.ListForMeterReadingAsync(tech, null, null)).Items);

        Assert.Equal(s.MyAssetId, row.AssetId);
        Assert.Equal(9000, row.LastTonerCounter);
        Assert.InRange(row.LastTonerAt!.Value, DateTime.UtcNow.AddDays(-11), DateTime.UtcNow.AddDays(-9));
        Assert.Equal(3, row.TonerUnitsLast90Days);   // 2 + 1; el de hace 200 días no cuenta
        Assert.True(row.LastTonerDeliveredToUser);    // el último se dejó al usuario para que lo cambie
        Assert.False(string.IsNullOrWhiteSpace(row.LastTonerItemName));
    }

    [Fact]
    public async Task UnaMaquinaSinToner_NoTraeDatosDeToner()
    {
        var s = await SeedAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = new AssetService(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db));

        var row = Assert.Single((await service.ListForMeterReadingAsync(new RequestingUser(s.UserId, RoleNames.Tecnico, null, s.TechnicianId), null, null)).Items);

        Assert.Null(row.LastTonerAt);
        Assert.Null(row.LastTonerCounter);
        Assert.Equal(0, row.TonerUnitsLast90Days);
    }

    // ── AUDIT.md H-11 (Paso 3): filtros en el servidor para el listado de lecturas ───────────────────

    private static async Task<(string DbName, Guid CityBogota, Guid CityCali, Guid ClientA, Guid ClientB)> SeedFilterableAsync()
    {
        var dbName = Guid.NewGuid().ToString();
        using var db = TonerTestDb.CreateContext(dbName);
        var bogota = TestEntities.City("Bogotá");
        var cali = TestEntities.City("Cali", "Valle del Cauca");
        var clientA = TestEntities.Client("Papelería Andina");
        var clientB = TestEntities.Client("Notaría Central");
        var locA = TestEntities.ClientLocation(clientA, bogota, "Sede Norte");
        var locB = TestEntities.ClientLocation(clientB, cali, "Sede Centro");
        var brand = TestEntities.AssetBrand("Ricoh");
        var model = TestEntities.AssetModel(brand);

        Asset Installed(ClientLocation l, Client c, string serial)
        {
            var a = TestEntities.Asset(model, AssetLifecycleStatus.Instalado, l.Id);
            a.ClientId = c.Id;
            a.SerialNumber = serial;
            return a;
        }

        db.AddRange(bogota, cali, clientA, clientB, locA, locB, brand, model,
            Installed(locA, clientA, "SN-AAA-1"), Installed(locA, clientA, "SN-AAA-2"), Installed(locB, clientB, "SN-BBB-1"));
        await db.SaveChangesAsync();
        return (dbName, bogota.Id, cali.Id, clientA.Id, clientB.Id);
    }

    [Fact]
    public async Task ListForMeterReading_FiltraPorCiudadClienteYTexto_EnElServidor()
    {
        var s = await SeedFilterableAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = new AssetService(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db));
        var staff = new RequestingUser(Guid.NewGuid(), RoleNames.Coordinador, null, null);

        var byCity = await service.ListForMeterReadingAsync(staff, null, null, new MeterReadingListFilter(CityId: s.CityCali));
        Assert.Equal(new[] { "SN-BBB-1" }, byCity.Items.Select(i => i.SerialNumber));
        Assert.Equal(1, byCity.TotalCount);

        var byClient = await service.ListForMeterReadingAsync(staff, null, null, new MeterReadingListFilter(ClientId: s.ClientA));
        Assert.Equal(2, byClient.TotalCount);

        var byText = await service.ListForMeterReadingAsync(staff, null, null, new MeterReadingListFilter(Search: "NOTARÍA"));
        Assert.Equal(new[] { "SN-BBB-1" }, byText.Items.Select(i => i.SerialNumber));

        var bySerial = await service.ListForMeterReadingAsync(staff, null, null, new MeterReadingListFilter(Search: "aaa-2"));
        Assert.Equal(new[] { "SN-AAA-2" }, bySerial.Items.Select(i => i.SerialNumber));
    }

    [Fact]
    public async Task ListForMeterReading_UnTecnicoNoAmpliaSuAlcancePasandoOtroClienteOCiudad()
    {
        var s = await SeedFilterableAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = new AssetService(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db));
        var techUser = Guid.NewGuid();
        var technicianId = Guid.NewGuid(); // sin activos vinculados ni zona

        var tech = new RequestingUser(techUser, RoleNames.Tecnico, null, technicianId);
        var result = await service.ListForMeterReadingAsync(tech, null, null, new MeterReadingListFilter(ClientId: s.ClientA));

        Assert.Empty(result.Items);
    }

    // ── AUDIT.md H-11 (Paso 3): filtros del servidor en el listado de activos ────────────────────────

    [Fact]
    public async Task ListAssets_FiltraPorSedeEstadoCiudadClienteYTexto_EnElServidor()
    {
        var s = await SeedFilterableAsync();
        Guid locationB, clientA;
        using (var arrange = TonerTestDb.CreateContext(s.DbName))
        {
            // Un activo en bodega, para el filtro por estado.
            var model = await arrange.AssetModels.FirstAsync();
            var stored = TestEntities.Asset(model, AssetLifecycleStatus.EnBodega);
            stored.SerialNumber = "SN-BODEGA";
            arrange.Add(stored);
            await arrange.SaveChangesAsync();
            locationB = (await arrange.ClientLocations.FirstAsync(l => l.Name == "Sede Centro")).Id;
            clientA = s.ClientA;
        }

        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = new AssetService(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db));
        var staff = new RequestingUser(Guid.NewGuid(), RoleNames.Coordinador, null, null);

        string[] Serials(Toner.Application.Common.Paging.PagedResult<AssetDto> r) => r.Items.Select(i => i.SerialNumber).OrderBy(x => x).ToArray();

        Assert.Equal(new[] { "SN-BBB-1" }, Serials(await service.ListAsync(staff, null, null, new AssetListFilter(ClientLocationId: locationB))));
        Assert.Equal(new[] { "SN-BODEGA" }, Serials(await service.ListAsync(staff, null, null, new AssetListFilter(Status: "EnBodega"))));
        Assert.Equal(new[] { "SN-BBB-1" }, Serials(await service.ListAsync(staff, null, null, new AssetListFilter(CityId: s.CityCali))));
        Assert.Equal(new[] { "SN-AAA-1", "SN-AAA-2" }, Serials(await service.ListAsync(staff, null, null, new AssetListFilter(ClientId: clientA))));
        Assert.Equal(new[] { "SN-BBB-1" }, Serials(await service.ListAsync(staff, null, null, new AssetListFilter(Search: "NOTARÍA"))));
    }

    [Fact]
    public async Task ListAssets_UnClienteNoVeMasPorPasarElClientIdDeOtro_NiUnEstadoInvalidoEs500()
    {
        var s = await SeedFilterableAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);
        var service = new AssetService(db, new MaintenanceScheduleEngine(db), TestAssignment.Create(db));
        var asClientA = await TestClientUsers.SeedAsync(s.DbName, s.ClientA);

        var other = await service.ListAsync(asClientA, null, null, new AssetListFilter(ClientId: s.ClientB));
        Assert.Empty(other.Items);

        await Assert.ThrowsAsync<FluentValidation.ValidationException>(() =>
            service.ListAsync(asClientA, null, null, new AssetListFilter(Status: "NoExiste")));
    }
}
