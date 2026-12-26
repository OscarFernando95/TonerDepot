using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Toner.Application.Common.Exceptions;
using Toner.Application.Evidences;
using Toner.Application.Tests.TestSupport;
using Toner.Application.Technicians.Dtos;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;
using Toner.Infrastructure.Persistence;

namespace Toner.Application.Tests.Technicians;

// La instalación no tiene ticket ni orden: su firma del cliente cuelga del activo. Es obligatoria al cerrar la instalación
// (Resolved = true) y lleva el nombre y el cargo de quien firma.
public class InstallationSignatureTests
{
    private static readonly byte[] Png = { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0 };

    private sealed record Scenario(string DbName, Guid TechnicianId, Guid AssetId, Guid ClientId);

    // Activo pendiente de instalar en una sede, con el técnico ya en check-in sobre él.
    private static async Task<Scenario> SeedInstallationInCourseAsync(bool checkedIn = true)
    {
        var dbName = Guid.NewGuid().ToString();
        var zone = new Zone { Name = "Zona Norte" };
        var city = TestEntities.City("Neiva", "Huila");
        city.ZoneId = zone.Id;
        var client = TestEntities.Client();
        var location = TestEntities.ClientLocation(client, city, "Sede en zona");
        var brand = TestEntities.AssetBrand();
        var model = TestEntities.AssetModel(brand);
        var techRole = TestEntities.Role(RoleNames.Tecnico);
        var techUser = TestEntities.User(techRole);
        var technician = TestEntities.Technician(techUser, isActive: true, status: TechnicianStatus.Disponible);
        var asset = TestEntities.Asset(model, AssetLifecycleStatus.PendienteInstalacion, location.Id);

        using (var db = TonerTestDb.CreateContext(dbName))
        {
            db.AddRange(zone, city, client, location, brand, model, techRole, techUser, technician, asset);
            db.TechnicianZones.Add(new TechnicianZone { TechnicianId = technician.Id, ZoneId = zone.Id });
            await db.SaveChangesAsync();
        }

        if (checkedIn)
        {
            using var db = TonerTestDb.CreateContext(dbName);
            await TestCheckIn.Create(db).CheckInAsync(technician.Id, new CheckInRequest { AssetId = asset.Id });
        }

        return new Scenario(dbName, technician.Id, asset.Id, client.Id);
    }

    private static EvidenceService BuildEvidence(TonerDbContext db) =>
        new(db, new InMemoryEvidenceStorage(), Options.Create(new EvidenceOptions()), NullLogger<EvidenceService>.Instance);

    private static Task<Toner.Application.Evidences.Dtos.EvidenceDto> UploadSignatureAsync(
        Scenario s, string? name = "Marta Gómez", string? role = "Administradora", Guid? assetId = null, EvidenceKind kind = EvidenceKind.Firma)
    {
        var db = TonerTestDb.CreateContext(s.DbName);
        return BuildEvidence(db).UploadAsync(
            s.TechnicianId, kind, null, null, assetId ?? s.AssetId, new MemoryStream(Png), name, role);
    }

    private static Task<Toner.Application.Evidences.Dtos.EvidenceDto> UploadCounterPhotoAsync(Scenario s)
    {
        var db = TonerTestDb.CreateContext(s.DbName);
        return BuildEvidence(db).UploadAsync(
            s.TechnicianId, EvidenceKind.Contador, null, null, s.AssetId, new MemoryStream(Png));
    }

    private static CheckOutRequest InstallationCheckOut(Guid? signatureId, Guid? counterPhotoId = null) => new()
    {
        Resolved = true, Area = "Recepción", InitialCounterValue = 1200,
        GeneralMaintenanceDone = true, UnitsMaintenanceDone = false, SignatureEvidenceId = signatureId,
        CounterEvidenceId = counterPhotoId
    };

    [Fact]
    public async Task CheckOut_InstalacionSinFirmaDelCliente_SeRechaza()
    {
        var s = await SeedInstallationInCourseAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);

        var ex = await Assert.ThrowsAsync<ValidationException>(() =>
            TestCheckIn.Create(db, requireSignature: true).CheckOutAsync(s.TechnicianId, InstallationCheckOut(null)));

        Assert.Contains("Debes recoger la firma del cliente antes de continuar.", ex.Message);
        Assert.Equal(AssetLifecycleStatus.PendienteInstalacion, (await db.Assets.SingleAsync()).LifecycleStatus);
    }

    [Fact]
    public async Task CheckOut_InstalacionConFirma_LaAtaALaVisitaYGuardaNombreYCargo()
    {
        var s = await SeedInstallationInCourseAsync();
        var firma = await UploadSignatureAsync(s, name: "  Marta Gómez  ", role: " Administradora ");

        var foto = await UploadCounterPhotoAsync(s);

        using (var db = TonerTestDb.CreateContext(s.DbName))
        {
            await TestCheckIn.Create(db, requireSignature: true).CheckOutAsync(s.TechnicianId, InstallationCheckOut(firma.Id, foto.Id));
        }

        using var check = TonerTestDb.CreateContext(s.DbName);
        Assert.Equal(2, await check.Evidences.CountAsync());
        var evidence = await check.Evidences.SingleAsync(e => e.Kind == EvidenceKind.Firma);
        Assert.Equal(s.AssetId, evidence.AssetId);
        Assert.Equal(s.ClientId, evidence.ClientId);
        Assert.Equal("Marta Gómez", evidence.SignerName);
        Assert.Equal("Administradora", evidence.SignerRole);
        var timeLogId = (await check.TimeLogs.SingleAsync()).Id;
        Assert.Equal(timeLogId, evidence.TimeLogId);
        Assert.Equal(timeLogId, (await check.Evidences.SingleAsync(e => e.Kind == EvidenceKind.Contador)).TimeLogId);
        Assert.Equal(AssetLifecycleStatus.Instalado, (await check.Assets.SingleAsync()).LifecycleStatus);
    }

    [Fact]
    public async Task CheckOut_InstalacionSinFotoDelContador_SeRechaza()
    {
        var s = await SeedInstallationInCourseAsync();
        var firma = await UploadSignatureAsync(s);
        using var db = TonerTestDb.CreateContext(s.DbName);

        var ex = await Assert.ThrowsAsync<ValidationException>(() =>
            TestCheckIn.Create(db, requirePhotos: true, requireSignature: true)
                .CheckOutAsync(s.TechnicianId, InstallationCheckOut(firma.Id)));

        Assert.Contains("la foto del contador", ex.Message);
        Assert.Equal(AssetLifecycleStatus.PendienteInstalacion, (await db.Assets.SingleAsync()).LifecycleStatus);
    }

    [Fact]
    public async Task CheckOut_InstalacionConUnaFirmaDeOtraVisita_SeRechaza()
    {
        var first = await SeedInstallationInCourseAsync();
        var firmaAjena = await UploadSignatureAsync(first);
        var other = await SeedInstallationInCourseAsync();
        using var db = TonerTestDb.CreateContext(other.DbName);

        // La firma pertenece al activo de otra base (otra instalación): no es de esta visita.
        await Assert.ThrowsAnyAsync<Exception>(() =>
            TestCheckIn.Create(db, requireSignature: true).CheckOutAsync(other.TechnicianId, InstallationCheckOut(firmaAjena.Id)));
    }

    [Fact]
    public async Task CheckOut_PausarUnaInstalacion_NoExigeLaFirma()
    {
        var s = await SeedInstallationInCourseAsync();
        using var db = TonerTestDb.CreateContext(s.DbName);

        await TestCheckIn.Create(db, requireSignature: true).CheckOutAsync(s.TechnicianId, new CheckOutRequest { Resolved = false });

        Assert.NotNull((await db.TimeLogs.SingleAsync()).EndTime);
    }

    [Fact]
    public async Task Upload_FirmaDeInstalacionSinCheckInEnCurso_EsProhibido()
    {
        var s = await SeedInstallationInCourseAsync(checkedIn: false);

        await Assert.ThrowsAsync<ForbiddenException>(() => UploadSignatureAsync(s));
    }

    [Theory]
    [InlineData(null, "Administradora")]
    [InlineData("Marta Gómez", null)]
    [InlineData("   ", "Administradora")]
    [InlineData("Marta Gómez", "   ")]
    public async Task Upload_FirmaSinNombreOSinCargo_SeRechaza(string? name, string? role)
    {
        var s = await SeedInstallationInCourseAsync();

        await Assert.ThrowsAsync<ValidationException>(() => UploadSignatureAsync(s, name, role));
    }

    [Fact]
    public async Task Upload_UnaInstalacionSoloAdmiteContadorYFirma_NoOtrasFotos()
    {
        var s = await SeedInstallationInCourseAsync();

        await Assert.ThrowsAsync<ValidationException>(() => UploadSignatureAsync(s, kind: EvidenceKind.Despues));
    }

    [Fact]
    public async Task List_PorActivo_DevuelveLaFirmaConSuFirmante()
    {
        var s = await SeedInstallationInCourseAsync();
        var firma = await UploadSignatureAsync(s);
        using (var link = TonerTestDb.CreateContext(s.DbName))
        {
            // La firma solo cuenta cuando el check-out la ata a la visita.
            (await link.Evidences.SingleAsync(e => e.Id == firma.Id)).TimeLogId = Guid.NewGuid();
            await link.SaveChangesAsync();
        }

        using var db = TonerTestDb.CreateContext(s.DbName);

        var listed = Assert.Single(await BuildEvidence(db).ListAsync(null, null, s.AssetId, requesterTechnicianId: null));

        Assert.Equal(firma.Id, listed.Id);
        Assert.Equal("Marta Gómez", listed.SignerName);
        Assert.Equal("Administradora", listed.SignerRole);
        Assert.Equal(s.AssetId, listed.AssetId);
    }
}
