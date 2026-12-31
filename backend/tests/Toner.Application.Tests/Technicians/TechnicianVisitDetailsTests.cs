using Toner.Application.Tests.TestSupport;
using Toner.Application.Technicians;
using Toner.Application.Technicians.Dtos;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Technicians;

// Detalle de auditoría de las visitas de un técnico: cliente, sede, equipo, trabajo, contador y firma.
public class TechnicianVisitDetailsTests
{
    private static readonly DateTime Start = new(2026, 12, 1, 14, 0, 0, DateTimeKind.Utc);

    private sealed record World(string DbName, Technician Technician, Client Client, ClientLocation Location, Asset Asset, User Reporter);

    private static async Task<World> SeedAsync()
    {
        var dbName = Guid.NewGuid().ToString();
        using var db = TonerTestDb.CreateContext(dbName);
        var city = TestEntities.City("Cali", "Valle del Cauca");
        var client = TestEntities.Client("Acme");
        var location = TestEntities.ClientLocation(client, city, "Sede Norte");
        var brand = TestEntities.AssetBrand("Ricoh");
        var model = TestEntities.AssetModel(brand);
        var asset = TestEntities.Asset(model, AssetLifecycleStatus.Instalado, location.Id);
        asset.ClientId = client.Id;
        asset.Area = "Contabilidad";
        var clientRole = TestEntities.Role(RoleNames.Cliente);
        var reporter = TestEntities.User(clientRole);
        var techRole = TestEntities.Role(RoleNames.Tecnico);
        var techUser = TestEntities.User(techRole);
        var technician = TestEntities.Technician(techUser);
        db.AddRange(city, client, location, brand, model, asset, clientRole, reporter, techRole, techUser, technician);
        await db.SaveChangesAsync();
        return new World(dbName, technician, client, location, asset, reporter);
    }

    private static async Task<IReadOnlyList<TimeLogDto>> VisitsAsync(World w)
    {
        using var db = TonerTestDb.CreateContext(w.DbName);
        // El calendario no participa en el listado de visitas.
        var service = new TechnicianService(db, null!, TimeProvider.System);
        return (await service.ListTimeLogsAsync(w.Technician.Id, null, null)).Items;
    }

    [Fact]
    public async Task VisitaDeTicket_TraeClienteSedeEquipoContadorYFirma()
    {
        var w = await SeedAsync();
        using (var db = TonerTestDb.CreateContext(w.DbName))
        {
            var ticket = TestEntities.ServiceTicket(w.Location, w.Reporter, ServiceTicketStatus.Resuelto, technicianId: w.Technician.Id);
            ticket.ClientId = w.Client.Id;
            ticket.AssetId = w.Asset.Id;
            var log = new TimeLog
            {
                TechnicianId = w.Technician.Id, ServiceTicketId = ticket.Id, ClientId = w.Client.Id,
                StartTime = Start, EndTime = Start.AddHours(1), Notes = "Se cambió el fusor"
            };
            Domain.Entities.Evidence Photo(EvidenceKind kind) => new()
            {
                ClientId = w.Client.Id, ServiceTicketId = ticket.Id, TimeLogId = log.Id, Kind = kind,
                UploadedByUserId = w.Technician.UserId, SignerName = kind == EvidenceKind.Firma ? "Ana Ruiz" : null,
                SignerRole = kind == EvidenceKind.Firma ? "Contadora" : null
            };
            MeterReading Reading(long value, DateTime createdAt) => new()
            {
                AssetId = w.Asset.Id, CounterValue = value, RegisteredByUserId = w.Technician.UserId, CreatedAt = createdAt
            };
            db.AddRange(ticket, log, Photo(EvidenceKind.Antes), Photo(EvidenceKind.Despues), Photo(EvidenceKind.Firma),
                Reading(1500, Start.AddHours(1)), Reading(9999, Start.AddDays(2)));
            await db.SaveChangesAsync();
        }

        var visit = Assert.Single(await VisitsAsync(w));

        Assert.Equal("Ticket", visit.WorkType);
        Assert.Equal("Acme", visit.ClientName);
        Assert.Equal("Sede Norte", visit.ClientLocationName);
        Assert.Equal("Cali", visit.CityName);
        Assert.Equal("Ricoh", visit.AssetBrandName);
        Assert.Equal("Contabilidad", visit.AssetArea);
        Assert.Equal("Impresora atascada", visit.WorkDescription);
        Assert.Equal("Resuelto", visit.WorkStatus);
        Assert.Equal(1500, visit.CounterValue);
        Assert.Equal("Ana Ruiz", visit.SignerName);
        Assert.Equal("Contadora", visit.SignerRole);
        Assert.Equal(2, visit.PhotoCount);
    }

    [Fact]
    public async Task VisitaDeOrden_SiElEquipoCambioDeCliente_NoMuestraLaSedeNueva()
    {
        var w = await SeedAsync();
        using (var db = TonerTestDb.CreateContext(w.DbName))
        {
            var contract = TestEntities.Contract(w.Client);
            var schedule = TestEntities.MaintenanceSchedule(w.Asset, contract);
            var order = TestEntities.MaintenanceOrder(schedule, w.Asset, technicianId: w.Technician.Id);
            order.ClientId = w.Client.Id;
            var log = new TimeLog { TechnicianId = w.Technician.Id, MaintenanceOrderId = order.Id, ClientId = w.Client.Id, StartTime = Start };
            var other = TestEntities.Client("Otro");
            db.AddRange(contract, schedule, order, log, other);
            var asset = await db.Assets.FindAsync(w.Asset.Id);
            asset!.ClientId = other.Id;
            await db.SaveChangesAsync();
        }

        var visit = Assert.Single(await VisitsAsync(w));

        Assert.Equal("Mantenimiento", visit.WorkType);
        Assert.Equal("Acme", visit.ClientName);
        Assert.Null(visit.ClientLocationName);
        Assert.Null(visit.CityName);
        Assert.Equal(w.Asset.SerialNumber, visit.AssetSerialNumber);
    }

    [Fact]
    public async Task VisitaDeInstalacion_TomaLaSedeDelEquipo()
    {
        var w = await SeedAsync();
        using (var db = TonerTestDb.CreateContext(w.DbName))
        {
            db.Add(new TimeLog { TechnicianId = w.Technician.Id, AssetId = w.Asset.Id, ClientId = w.Client.Id, StartTime = Start });
            await db.SaveChangesAsync();
        }

        var visit = Assert.Single(await VisitsAsync(w));

        Assert.Equal("Instalacion", visit.WorkType);
        Assert.Equal("Acme", visit.ClientName);
        Assert.Equal("Sede Norte", visit.ClientLocationName);
        Assert.Equal(w.Asset.Id, visit.AssetId);
        Assert.Null(visit.CounterValue);
    }
}
