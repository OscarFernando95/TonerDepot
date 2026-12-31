using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Toner.Application.Push;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;
using Toner.Infrastructure.Persistence;
using Toner.Infrastructure.Push;

namespace Toner.Application.Tests.Push;

public class PushChangeInterceptorTests
{
    private sealed class FakePushNotifier : IPushNotifier
    {
        private readonly SemaphoreSlim _signal = new(0);
        public List<(Guid[] TechnicianIds, PushMessage Message)> ToTechnicians { get; } = new();
        public List<PushMessage> ToStaff { get; } = new();
        public List<(Guid AssetId, PushMessage Message)> ToInstallers { get; } = new();
        public List<(Guid OrderId, PushMessage Message)> ToOrderTechnician { get; } = new();
        public List<(string Kind, Guid EntityId, PushMessage Message)> ToClients { get; } = new();

        public Task NotifyOrderTechnicianAsync(Guid orderId, PushMessage message, CancellationToken cancellationToken = default)
        {
            ToOrderTechnician.Add((orderId, message));
            _signal.Release();
            return Task.CompletedTask;
        }

        public Task NotifyInstallersAsync(Guid assetId, PushMessage message, CancellationToken cancellationToken = default)
        {
            ToInstallers.Add((assetId, message));
            _signal.Release();
            return Task.CompletedTask;
        }

        public Task NotifyTechniciansAsync(IReadOnlyCollection<Guid> technicianIds, PushMessage message, CancellationToken cancellationToken = default)
        {
            ToTechnicians.Add((technicianIds.ToArray(), message));
            _signal.Release();
            return Task.CompletedTask;
        }

        public Task NotifyStaffAsync(PushMessage message, CancellationToken cancellationToken = default)
        {
            ToStaff.Add(message);
            _signal.Release();
            return Task.CompletedTask;
        }

        public Task NotifyClientUsersAsync(string kind, Guid entityId, PushMessage message, CancellationToken cancellationToken = default)
        {
            ToClients.Add((kind, entityId, message));
            _signal.Release();
            return Task.CompletedTask;
        }

        public Task<bool> WaitAsync(int millis = 1500) => _signal.WaitAsync(millis);
    }

    private static TonerDbContext Ctx(string name, FakePushNotifier notifier) =>
        TonerTestDb.CreateContext(name, new PushChangeInterceptor(() => notifier, NullLogger<PushChangeInterceptor>.Instance));

    private static (ClientLocation Location, User Reporter, Technician TechA, Technician TechB, List<object> All) Seed()
    {
        var clientRole = TestEntities.Role(RoleNames.Cliente);
        var techRole = TestEntities.Role(RoleNames.Tecnico);
        var reporter = TestEntities.User(clientRole);
        var city = TestEntities.City();
        var client = TestEntities.Client();
        var location = TestEntities.ClientLocation(client, city);
        var userA = TestEntities.User(techRole);
        var userB = TestEntities.User(techRole);
        var techA = TestEntities.Technician(userA);
        var techB = TestEntities.Technician(userB);
        return (location, reporter, techA, techB, new List<object> { clientRole, techRole, reporter, city, client, location, userA, userB, techA, techB });
    }

    private static async Task<(string Db, Guid TicketId)> SeedTicket(
        (ClientLocation Location, User Reporter, Technician TechA, Technician TechB, List<object> All) seed,
        ServiceTicketStatus status, Guid? technicianId)
    {
        var db = Guid.NewGuid().ToString();
        using var arrange = TonerTestDb.CreateContext(db);
        var ticket = TestEntities.ServiceTicket(seed.Location, seed.Reporter, status, technicianId: technicianId);
        arrange.AddRange(seed.All);
        arrange.Add(ticket);
        await arrange.SaveChangesAsync();
        return (db, ticket.Id);
    }

    [Fact]
    public async Task TicketNuevoYaAsignado_AvisaAlTecnico_ConMensajeGenericoYSoloIds()
    {
        var seed = Seed();
        var dbName = Guid.NewGuid().ToString();
        using (var arrange = TonerTestDb.CreateContext(dbName))
        {
            arrange.AddRange(seed.All);
            await arrange.SaveChangesAsync();
        }

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var ticket = TestEntities.ServiceTicket(seed.Location, seed.Reporter, ServiceTicketStatus.Asignado, technicianId: seed.TechA.Id);
        db.Add(ticket);
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (techs, message) = Assert.Single(notifier.ToTechnicians);
        Assert.Equal(new[] { seed.TechA.Id }, techs);
        Assert.Equal("Nuevo ticket asignado", message.Title);
        Assert.Equivalent(new Dictionary<string, string>
        {
            ["type"] = "ticket", ["id"] = ticket.Id.ToString(), ["event"] = "assigned"
        }, message.Data, strict: true);
        // Lo visible nunca lleva datos del servicio (puede verse con la pantalla bloqueada).
        Assert.DoesNotContain("Impresora", message.Title + message.Body);
        Assert.Empty(notifier.ToStaff);
    }

    [Fact]
    public async Task AsignarUnTicketSinTecnico_AvisaAlTecnicoNuevo()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.SinAsignar, null);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var ticket = await db.ServiceTickets.SingleAsync(t => t.Id == ticketId);
        ticket.TechnicianId = seed.TechB.Id;
        ticket.Status = ServiceTicketStatus.Asignado;
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (techs, message) = Assert.Single(notifier.ToTechnicians);
        Assert.Equal(new[] { seed.TechB.Id }, techs);
        Assert.Equal("assigned", message.Data["event"]);
    }

    [Fact]
    public async Task Reasignar_AvisaAlNuevoQueSeLoAsignaronYAlAnteriorQueYaNoLoTiene()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.Asignado, seed.TechA.Id);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        (await db.ServiceTickets.SingleAsync(t => t.Id == ticketId)).TechnicianId = seed.TechB.Id;
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        Assert.True(await notifier.WaitAsync());
        Assert.Equivalent(new[]
        {
            (seed.TechB.Id, "assigned"),
            (seed.TechA.Id, "removed")
        }, notifier.ToTechnicians.Select(n => (n.TechnicianIds.Single(), n.Message.Data["event"])), strict: true);
    }

    [Fact]
    public async Task CancelarUnTicketAsignado_AvisaAlTecnico()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.Asignado, seed.TechA.Id);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        (await db.ServiceTickets.SingleAsync(t => t.Id == ticketId)).Status = ServiceTicketStatus.Cancelado;
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (techs, message) = Assert.Single(notifier.ToTechnicians);
        Assert.Equal(new[] { seed.TechA.Id }, techs);
        Assert.Equal("cancelled", message.Data["event"]);
    }

    [Fact]
    public async Task TicketQueQuedaSinAsignar_AvisaAlStaff_NoAlTecnico()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.Abierto, null);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        (await db.ServiceTickets.SingleAsync(t => t.Id == ticketId)).Status = ServiceTicketStatus.SinAsignar;
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var message = Assert.Single(notifier.ToStaff);
        Assert.Equal("unassigned", message.Data["event"]);
        Assert.Empty(notifier.ToTechnicians);
    }

    [Fact]
    public async Task OrdenAsignada_AvisaAlTecnico_ConTipoOrder()
    {
        var seed = Seed();
        var dbName = Guid.NewGuid().ToString();
        var model = TestEntities.AssetModel(TestEntities.AssetBrand());
        var asset = TestEntities.Asset(model);
        var schedule = TestEntities.MaintenanceSchedule(asset, new Contract { Id = Guid.NewGuid() });
        using (var arrange = TonerTestDb.CreateContext(dbName))
        {
            arrange.AddRange(seed.All);
            arrange.AddRange(model, asset, schedule);
            await arrange.SaveChangesAsync();
        }

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var order = TestEntities.MaintenanceOrder(schedule, asset, MaintenanceOrderStatus.Asignada, seed.TechA.Id);
        db.Add(order);
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (_, message) = Assert.Single(notifier.ToTechnicians);
        Assert.Equal("Nueva orden de mantenimiento", message.Title);
        Assert.Equal("order", message.Data["type"]);
    }

    [Fact]
    public async Task CambiosQueNoTocanLaAsignacion_NoAvisanNada()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.Asignado, seed.TechA.Id);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var ticket = await db.ServiceTickets.SingleAsync(t => t.Id == ticketId);
        ticket.Description = "Otra descripción";
        ticket.Status = ServiceTicketStatus.EnProceso;
        await db.SaveChangesAsync();

        // Solo el cliente se entera de que ya lo están atendiendo; ni el técnico ni el staff reciben nada.
        Assert.True(await notifier.WaitAsync());
        Assert.False(await notifier.WaitAsync(300));
        Assert.Empty(notifier.ToTechnicians);
        Assert.Empty(notifier.ToStaff);
        var (kind, _, message) = Assert.Single(notifier.ToClients);
        Assert.Equal("client-ticket", kind);
        Assert.Equal("inprogress", message.Data["event"]);
    }

    [Fact]
    public async Task SiElEnvioFalla_ElGuardadoYaConfirmadoNoSeRompe()
    {
        var seed = Seed();
        var dbName = Guid.NewGuid().ToString();
        using (var arrange = TonerTestDb.CreateContext(dbName))
        {
            arrange.AddRange(seed.All);
            await arrange.SaveChangesAsync();
        }

        using var db = TonerTestDb.CreateContext(dbName,
            new PushChangeInterceptor(() => throw new InvalidOperationException("FCM caído"), NullLogger<PushChangeInterceptor>.Instance));
        var ticket = TestEntities.ServiceTicket(seed.Location, seed.Reporter, ServiceTicketStatus.Asignado, technicianId: seed.TechA.Id);
        db.Add(ticket);
        await db.SaveChangesAsync();

        using var check = TonerTestDb.CreateContext(dbName);
        Assert.True(await check.ServiceTickets.AnyAsync(t => t.Id == ticket.Id));
    }

    private static async Task<(string Db, Guid AssetId)> SeedAsset(AssetLifecycleStatus status)
    {
        var db = Guid.NewGuid().ToString();
        using var arrange = TonerTestDb.CreateContext(db);
        var model = TestEntities.AssetModel(TestEntities.AssetBrand());
        var asset = TestEntities.Asset(model, status);
        arrange.AddRange(model, asset);
        await arrange.SaveChangesAsync();
        return (db, asset.Id);
    }

    [Fact]
    public async Task EquipoQuePasaAPendienteDeInstalar_AvisaALosInstaladoresDeLaZona_SinTecnicoNiStaff()
    {
        var (dbName, assetId) = await SeedAsset(AssetLifecycleStatus.EnBodega);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        (await db.Assets.SingleAsync(a => a.Id == assetId)).LifecycleStatus = AssetLifecycleStatus.PendienteInstalacion;
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (id, message) = Assert.Single(notifier.ToInstallers);
        Assert.Equal(assetId, id);
        Assert.Equal("Instalación disponible", message.Title);
        Assert.Equivalent(new Dictionary<string, string>
        {
            ["type"] = "installation", ["id"] = assetId.ToString(), ["event"] = "available"
        }, message.Data, strict: true);
        Assert.Empty(notifier.ToTechnicians);
        Assert.Empty(notifier.ToStaff);
    }

    [Fact]
    public async Task EquipoNuevoYaPendienteDeInstalar_TambienAvisa()
    {
        var dbName = Guid.NewGuid().ToString();
        var model = TestEntities.AssetModel(TestEntities.AssetBrand());
        using (var arrange = TonerTestDb.CreateContext(dbName))
        {
            arrange.Add(model);
            await arrange.SaveChangesAsync();
        }

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        db.Add(TestEntities.Asset(model, AssetLifecycleStatus.PendienteInstalacion));
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        Assert.Single(notifier.ToInstallers);
    }

    [Fact]
    public async Task CambiosDeEquipoQueNoLoDejanPendienteDeInstalar_NoAvisan()
    {
        var (dbName, assetId) = await SeedAsset(AssetLifecycleStatus.PendienteInstalacion);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var asset = await db.Assets.SingleAsync(a => a.Id == assetId);
        asset.SerialNumber = "OTRO-SERIAL"; // ya estaba pendiente: no es un cambio de estado
        await db.SaveChangesAsync();
        asset.LifecycleStatus = AssetLifecycleStatus.Instalado; // sale de pendiente: a los técnicos no se les avisa...
        await db.SaveChangesAsync();

        // ...pero el cliente sí se entera de que su equipo quedó instalado.
        Assert.True(await notifier.WaitAsync());
        Assert.False(await notifier.WaitAsync(300));
        Assert.Empty(notifier.ToInstallers);
        var (kind, _, message) = Assert.Single(notifier.ToClients);
        Assert.Equal("client-asset", kind);
        Assert.Equal("installed", message.Data["event"]);
    }

    private static async Task<(string Db, MaintenanceOrder Order, User Client, User Tech)> SeedOrderAsync()
    {
        var dbName = Guid.NewGuid().ToString();
        using var arrange = TonerTestDb.CreateContext(dbName);
        var model = TestEntities.AssetModel(TestEntities.AssetBrand());
        var asset = TestEntities.Asset(model);
        var schedule = TestEntities.MaintenanceSchedule(asset, new Contract { Id = Guid.NewGuid() });
        var clientUser = TestEntities.User(TestEntities.Role(RoleNames.Cliente));
        var techUser = TestEntities.User(TestEntities.Role(RoleNames.Tecnico));
        var order = TestEntities.MaintenanceOrder(schedule, asset, MaintenanceOrderStatus.Asignada);
        order.ClientId = Guid.NewGuid();
        arrange.AddRange(model, asset, schedule, clientUser, techUser, order);
        await arrange.SaveChangesAsync();
        return (dbName, order, clientUser, techUser);
    }

    [Fact]
    public async Task ComentarioDelCliente_AvisaAlTecnicoDeLaOrden_ConTipoOrderYSoloIds()
    {
        var (dbName, order, client, _) = await SeedOrderAsync();
        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        db.Add(new MaintenanceOrderComment
        {
            MaintenanceOrderId = order.Id, ClientId = order.ClientId, AuthorUserId = client.Id,
            AuthorRole = RoleNames.Cliente, Kind = OrderCommentKind.Comentario, Body = "Ese día no puedo"
        });
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (orderId, message) = Assert.Single(notifier.ToOrderTechnician);
        Assert.Equal(order.Id, orderId);
        Assert.Equal("Comentario del cliente", message.Title);
        Assert.Equivalent(new Dictionary<string, string>
        {
            ["type"] = "order", ["id"] = order.Id.ToString(), ["event"] = "commented"
        }, message.Data, strict: true);
        // El texto del cliente nunca viaja en el aviso.
        Assert.DoesNotContain("Ese día", message.Title + message.Body);
    }

    [Fact]
    public async Task LoQueEscribenElTecnicoOElStaff_OLasProgramaciones_NoAvisanAlTecnicoNiAlStaff_PeroSiAlCliente()
    {
        var (dbName, order, _, tech) = await SeedOrderAsync();
        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        db.Add(new MaintenanceOrderComment
        {
            MaintenanceOrderId = order.Id, ClientId = order.ClientId, AuthorUserId = tech.Id,
            AuthorRole = RoleNames.Tecnico, Kind = OrderCommentKind.Comentario, Body = "Paso el jueves"
        });
        db.Add(new MaintenanceOrderComment
        {
            MaintenanceOrderId = order.Id, ClientId = order.ClientId, AuthorUserId = tech.Id,
            AuthorRole = RoleNames.Tecnico, Kind = OrderCommentKind.Programacion, PlannedAt = DateTime.UtcNow.AddDays(3)
        });
        db.Add(new MaintenanceOrderComment
        {
            MaintenanceOrderId = order.Id, ClientId = order.ClientId, AuthorUserId = tech.Id,
            AuthorRole = RoleNames.Coordinador, Kind = OrderCommentKind.Comentario, Body = "Ok"
        });
        await db.SaveChangesAsync();

        // Dos comentarios iguales en el mismo guardado se juntan en un solo aviso: programada + mensaje.
        for (var i = 0; i < 2; i++)
        {
            Assert.True(await notifier.WaitAsync());
        }

        Assert.Empty(notifier.ToOrderTechnician);
        Assert.Empty(notifier.ToStaff);
        Assert.Empty(notifier.ToTechnicians);
        Assert.Equal(
            new[] { "commented", "scheduled" },
            notifier.ToClients.Select(c => c.Message.Data["event"]).Order().ToArray());
        Assert.All(notifier.ToClients, c => Assert.Equal("client-order", c.Kind));
        Assert.All(notifier.ToClients, c => Assert.Equal(order.Id, c.EntityId));
    }

    // MANT-4: lo que el técnico se asigna a sí mismo (inicia su mantenimiento o toma uno libre) queda en el historial con
    // ese tipo en el mismo guardado; avisarle de lo que acaba de hacer él es ruido, pero el técnico anterior sí se entera.
    private static async Task<(string Db, Guid ClientId)> SeedTechniciansAsync((ClientLocation Location, User Reporter, Technician TechA, Technician TechB, List<object> All) seed)
    {
        var db = Guid.NewGuid().ToString();
        using var arrange = TonerTestDb.CreateContext(db);
        arrange.AddRange(seed.All);
        await arrange.SaveChangesAsync();
        return (db, seed.Location.ClientId);
    }

    private static MaintenanceOrder OrderFor(Guid clientId, Guid technicianId) => new()
    {
        MaintenanceScheduleId = Guid.NewGuid(), AssetId = Guid.NewGuid(), ClientId = clientId, IsManual = true,
        Status = MaintenanceOrderStatus.Asignada, TechnicianId = technicianId, ScheduledDate = DateTime.UtcNow, IncludesUnits = true
    };

    [Theory]
    [InlineData(AssignmentType.IniciadaPorTecnico, false)]
    [InlineData(AssignmentType.Automatica, true)]
    [InlineData(AssignmentType.Manual, true)]
    public async Task OrdenNuevaAsignada_SoloAvisaAlTecnico_SiNoSeLaAsignoElMismo(AssignmentType type, bool expectPush)
    {
        var seed = Seed();
        var (dbName, clientId) = await SeedTechniciansAsync(seed);
        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var order = OrderFor(clientId, seed.TechA.Id);
        db.Add(order);
        db.Add(new AssignmentHistory { MaintenanceOrderId = order.Id, ClientId = clientId, TechnicianId = seed.TechA.Id, AssignmentType = type });
        await db.SaveChangesAsync();

        Assert.Equal(expectPush, await notifier.WaitAsync(400));
        Assert.Equal(expectPush ? 1 : 0, notifier.ToTechnicians.Count);
    }

    [Fact]
    public async Task TomarUnaOrdenDeOtroTecnico_NoAvisaAlQueLaToma_PeroSiAlQueLaPierde()
    {
        var seed = Seed();
        var (dbName, clientId) = await SeedTechniciansAsync(seed);
        var order = OrderFor(clientId, seed.TechA.Id);
        using (var arrange = TonerTestDb.CreateContext(dbName))
        {
            arrange.Add(order);
            await arrange.SaveChangesAsync();
        }

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var tracked = await db.MaintenanceOrders.SingleAsync(o => o.Id == order.Id);
        tracked.TechnicianId = seed.TechB.Id;
        db.Add(new AssignmentHistory { MaintenanceOrderId = order.Id, ClientId = clientId, TechnicianId = seed.TechB.Id, AssignmentType = AssignmentType.Reclamada });
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (techs, message) = Assert.Single(notifier.ToTechnicians);
        Assert.Equal(new[] { seed.TechA.Id }, techs);
        Assert.Equal("Cambio en tus asignaciones", message.Title);
        Assert.False(await notifier.WaitAsync(300));
    }

    [Fact]
    public async Task TicketQueSeResuelve_AvisaAlCliente_ConMensajeGenericoYSoloIds()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.EnProceso, seed.TechA.Id);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var ticket = await db.ServiceTickets.SingleAsync(t => t.Id == ticketId);
        ticket.Status = ServiceTicketStatus.Resuelto;
        await db.SaveChangesAsync();

        Assert.True(await notifier.WaitAsync());
        var (kind, entityId, message) = Assert.Single(notifier.ToClients);
        Assert.Equal("client-ticket", kind);
        Assert.Equal(ticketId, entityId);
        Assert.Equal("Ticket resuelto", message.Title);
        Assert.Equivalent(new Dictionary<string, string>
        {
            ["type"] = "client-ticket", ["id"] = ticketId.ToString(), ["event"] = "resolved"
        }, message.Data, strict: true);
        Assert.Empty(notifier.ToStaff);
        Assert.Empty(notifier.ToTechnicians);
    }

    [Fact]
    public async Task TicketReabierto_NoLeAvisaAlClienteQueLoEstanAtendiendo()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.Resuelto, seed.TechA.Id);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);
        var ticket = await db.ServiceTickets.FirstAsync(t => t.Id == ticketId);
        ticket.Status = ServiceTicketStatus.EnProceso;
        await db.SaveChangesAsync();

        await notifier.WaitAsync(500);
        Assert.Empty(notifier.ToClients);
    }

    [Fact]
    public async Task TicketQueUnTecnicoToma_AvisaAlCliente_PeroUnoNuevoSinTecnicoNo()
    {
        var seed = Seed();
        var (dbName, ticketId) = await SeedTicket(seed, ServiceTicketStatus.SinAsignar, null);

        var notifier = new FakePushNotifier();
        using var db = Ctx(dbName, notifier);

        // Uno nuevo y sin técnico: el cliente acaba de reportarlo, no hay nada que contarle.
        db.Add(TestEntities.ServiceTicket(seed.Location, seed.Reporter, ServiceTicketStatus.SinAsignar, technicianId: null));
        await db.SaveChangesAsync();
        Assert.True(await notifier.WaitAsync()); // el aviso al staff por "sin asignar"
        Assert.Empty(notifier.ToClients);

        var ticket = await db.ServiceTickets.SingleAsync(t => t.Id == ticketId);
        ticket.TechnicianId = seed.TechA.Id;
        ticket.Status = ServiceTicketStatus.Asignado;
        await db.SaveChangesAsync();

        var waited = 0;
        while (notifier.ToClients.Count == 0 && waited++ < 5)
        {
            await notifier.WaitAsync();
        }

        var (_, _, message) = Assert.Single(notifier.ToClients);
        Assert.Equal("assigned", message.Data["event"]);
        Assert.Equal("Técnico asignado", message.Title);
    }
}
