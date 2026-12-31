using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Toner.Application.Technicians.Dtos;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Tests.Technicians;

/// Visita de un ticket reabierto: no repite las fotos ni la firma; solo el contador y su foto.
public class ReopenedVisitTests
{
    private sealed record Scenario(string DbName, Guid TechnicianId, Guid TechnicianUserId, Guid TicketId);

    private static async Task<Scenario> SeedAsync(bool reopened, bool withPrinter)
    {
        var dbName = Guid.NewGuid().ToString();
        using var db = TonerTestDb.CreateContext(dbName);
        var clientRole = TestEntities.Role(RoleNames.Cliente);
        var user = TestEntities.User(clientRole);
        var city = TestEntities.City();
        var client = TestEntities.Client();
        var location = TestEntities.ClientLocation(client, city);
        var techRole = TestEntities.Role(RoleNames.Tecnico);
        var techUser = TestEntities.User(techRole);
        var technician = TestEntities.Technician(techUser, isActive: true, status: TechnicianStatus.Disponible);
        var ticket = TestEntities.ServiceTicket(location, user, ServiceTicketStatus.EnProceso, technicianId: technician.Id);
        ticket.ReopenedAt = reopened ? DateTime.UtcNow : null;
        db.AddRange(clientRole, user, city, client, location, techRole, techUser, technician, ticket);

        if (withPrinter)
        {
            var brand = TestEntities.AssetBrand();
            var model = TestEntities.AssetModel(brand);
            var asset = TestEntities.Asset(model, AssetLifecycleStatus.Instalado, location.Id);
            db.AddRange(brand, model, asset);
            ticket.AssetId = asset.Id;
        }

        await db.SaveChangesAsync();
        return new Scenario(dbName, technician.Id, techUser.Id, ticket.Id);
    }

    private static async Task CheckInAsync(Scenario s)
    {
        using var db = TonerTestDb.CreateContext(s.DbName);
        await TestCheckIn.Create(db, requirePhotos: true, requireSignature: true)
            .CheckInAsync(s.TechnicianId, new CheckInRequest { ServiceTicketId = s.TicketId });
    }

    private static async Task CheckOutAsync(Scenario s, CheckOutRequest request)
    {
        using var db = TonerTestDb.CreateContext(s.DbName);
        await TestCheckIn.Create(db, requirePhotos: true, requireSignature: true).CheckOutAsync(s.TechnicianId, request);
    }

    private static async Task<Guid> AddCounterPhotoAsync(Scenario s)
    {
        using var db = TonerTestDb.CreateContext(s.DbName);
        var evidence = new Domain.Entities.Evidence
        {
            Kind = EvidenceKind.Contador,
            ServiceTicketId = s.TicketId,
            UploadedByUserId = s.TechnicianUserId,
            FileUrl = "contador.jpg",
            FileName = "contador.jpg",
            ContentType = "image/jpeg"
        };
        db.Evidences.Add(evidence);
        await db.SaveChangesAsync();
        return evidence.Id;
    }

    [Fact]
    public async Task NotReopened_CheckInStillRequiresTheBeforePhoto()
    {
        var s = await SeedAsync(reopened: false, withPrinter: true);

        await Assert.ThrowsAsync<ValidationException>(() => CheckInAsync(s));
    }

    [Fact]
    public async Task Reopened_ResolvesWithCounterAndItsPhotoOnly()
    {
        var s = await SeedAsync(reopened: true, withPrinter: true);
        await CheckInAsync(s);
        var photo = await AddCounterPhotoAsync(s);

        await CheckOutAsync(s, new CheckOutRequest { Resolved = true, InitialCounterValue = 1500, CounterEvidenceId = photo });

        using var db = TonerTestDb.CreateContext(s.DbName);
        Assert.Equal(ServiceTicketStatus.Resuelto, (await db.ServiceTickets.SingleAsync(t => t.Id == s.TicketId)).Status);
        Assert.Equal(1500, (await db.MeterReadings.SingleAsync()).CounterValue);
    }

    [Theory]
    [InlineData(null)]
    [InlineData(1500L)]
    public async Task Reopened_PrinterWithoutCounterOrItsPhoto_IsRejected(long? counter)
    {
        var s = await SeedAsync(reopened: true, withPrinter: true);
        await CheckInAsync(s);

        await Assert.ThrowsAsync<ValidationException>(() =>
            CheckOutAsync(s, new CheckOutRequest { Resolved = true, InitialCounterValue = counter }));
    }

    [Fact]
    public async Task Reopened_WithoutCataloguedEquipment_AsksForNothing()
    {
        var s = await SeedAsync(reopened: true, withPrinter: false);
        await CheckInAsync(s);

        await CheckOutAsync(s, new CheckOutRequest { Resolved = true });
    }
}
