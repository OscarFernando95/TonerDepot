using Npgsql;

namespace Toner.Application.Tests.Rls;

// TicketRequiredParts lleva su propio ClientId y dos políticas (ver la migración AddTicketRequiredParts). Estos tests
// hablan SQL directo como los roles de la app, por debajo de los filtros de C#.
[Collection(nameof(RlsFixtureCollection))]
public class TicketRequiredPartsRlsTests
{
    private readonly RlsFixture _fixture;

    public TicketRequiredPartsRlsTests(RlsFixture fixture) => _fixture = fixture;

    private static readonly Guid LocationA = Guid.Parse("aaaaaaaa-0000-0000-0000-000000000001");
    private static readonly Guid LocationB = Guid.Parse("bbbbbbbb-0000-0000-0000-000000000002");

    private sealed record Seeded(Guid ItemId, Guid TicketA, Guid TicketB, Guid PartA, Guid PartB);

    private static async Task<int> ExecAsync(NpgsqlConnection c, string sql, params (string, object)[] args)
    {
        await using var cmd = c.CreateCommand();
        cmd.CommandText = sql;
        foreach (var (n, v) in args) cmd.Parameters.AddWithValue(n, v);
        return await cmd.ExecuteNonQueryAsync();
    }

    private static async Task<List<Guid>> VisiblePartsAsync(NpgsqlConnection c, Seeded s)
    {
        await using var cmd = c.CreateCommand();
        cmd.CommandText = @"SELECT ""Id"" FROM ""TicketRequiredParts"" WHERE ""InventoryItemId"" = @i ORDER BY ""Quantity""";
        cmd.Parameters.AddWithValue("i", s.ItemId);
        await using var reader = await cmd.ExecuteReaderAsync();
        var ids = new List<Guid>();
        while (await reader.ReadAsync()) ids.Add(reader.GetGuid(0));
        return ids;
    }

    private static async Task<NpgsqlConnection> OpenOwnerAsync()
    {
        var c = new NpgsqlConnection(PostgresFactAttribute.OwnerConnectionString);
        await c.OpenAsync();
        return c;
    }

    // Misma sesión que arma TenantContextInterceptor: staff = SET ROLE toner_app_staff; cliente = rol de la app +
    // app.current_client_id.
    private static async Task<NpgsqlConnection> OpenAsAsync(bool isStaff, Guid? clientId)
    {
        var c = new NpgsqlConnection(PostgresFactAttribute.ConnectionString);
        await c.OpenAsync();
        await ExecAsync(c, "SELECT set_config('role', @role, false), set_config('app.current_client_id', @c, false)",
            ("role", isStaff ? "toner_app_staff" : "none"), ("c", clientId?.ToString() ?? string.Empty));
        return c;
    }

    private static Task<int> InsertPartAsync(NpgsqlConnection c, Guid id, Guid ticketId, Guid clientId, Guid itemId, int quantity) =>
        ExecAsync(c, @"INSERT INTO ""TicketRequiredParts"" (""Id"",""ServiceTicketId"",""ClientId"",""InventoryItemId"",""Quantity"",""CreatedAt"")
                       VALUES (@id,@t,@c,@i,@q,now())",
            ("id", id), ("t", ticketId), ("c", clientId), ("i", itemId), ("q", quantity));

    // Un ítem propio y, por cliente, un ticket con una pieza obligatoria (cantidad 1 para A, 2 para B).
    private async Task<Seeded> SeedAsync()
    {
        await _fixture.EnsureSeededAsync();
        var s = new Seeded(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());

        await using var owner = await OpenOwnerAsync();
        await ExecAsync(owner, @"INSERT INTO ""InventoryItems"" (""Id"",""Name"",""Category"",""MinimumStock"",""IsActive"",""CreatedAt"") VALUES (@i,@n,'Repuesto',0,true,now())",
            ("i", s.ItemId), ("n", "Pieza RLS " + s.ItemId));
        await ExecAsync(owner, @"INSERT INTO ""ServiceTickets"" (""Id"",""ClientLocationId"",""ClientId"",""ReportedByUserId"",""Description"",""Status"",""Priority"",""CreatedAt"")
                                 VALUES (@ta,@la,@ca,@u,'Pieza obligatoria A','Abierto','Media',now()),
                                        (@tb,@lb,@cb,@u,'Pieza obligatoria B','Abierto','Media',now())",
            ("ta", s.TicketA), ("la", LocationA), ("ca", RlsFixture.ClientA),
            ("tb", s.TicketB), ("lb", LocationB), ("cb", RlsFixture.ClientB), ("u", RlsFixture.FixtureUserId));
        await InsertPartAsync(owner, s.PartA, s.TicketA, RlsFixture.ClientA, s.ItemId, 1);
        await InsertPartAsync(owner, s.PartB, s.TicketB, RlsFixture.ClientB, s.ItemId, 2);
        return s;
    }

    private static async Task CleanupAsync(Seeded s)
    {
        await using var owner = await OpenOwnerAsync();
        await ExecAsync(owner, @"DELETE FROM ""TicketRequiredParts"" WHERE ""InventoryItemId"" = @i", ("i", s.ItemId));
        await ExecAsync(owner, @"DELETE FROM ""ServiceTickets"" WHERE ""Id"" IN (@a,@b)", ("a", s.TicketA), ("b", s.TicketB));
        await ExecAsync(owner, @"DELETE FROM ""InventoryItems"" WHERE ""Id"" = @i", ("i", s.ItemId));
    }

    [PostgresFact]
    public async Task Cliente_SoloVeSusPiezas_SinContextoNinguna_YStaffTodas()
    {
        var s = await SeedAsync();
        try
        {
            await using var asA = await OpenAsAsync(isStaff: false, RlsFixture.ClientA);
            Assert.Equal(new[] { s.PartA }, await VisiblePartsAsync(asA, s));

            await using var asB = await OpenAsAsync(isStaff: false, RlsFixture.ClientB);
            Assert.Equal(new[] { s.PartB }, await VisiblePartsAsync(asB, s));

            await using var asNobody = await OpenAsAsync(isStaff: false, null);
            Assert.Empty(await VisiblePartsAsync(asNobody, s));

            await using var asStaff = await OpenAsAsync(isStaff: true, null);
            Assert.Equal(new[] { s.PartA, s.PartB }, await VisiblePartsAsync(asStaff, s));
        }
        finally
        {
            await CleanupAsync(s);
        }
    }

    [PostgresFact]
    public async Task Cliente_NoPuedeCambiarNiBorrarLasPiezasDeOtro()
    {
        var s = await SeedAsync();
        try
        {
            await using var asA = await OpenAsAsync(isStaff: false, RlsFixture.ClientA);
            Assert.Equal(0, await ExecAsync(asA, @"UPDATE ""TicketRequiredParts"" SET ""Quantity"" = 99 WHERE ""Id"" = @id", ("id", s.PartB)));
            Assert.Equal(0, await ExecAsync(asA, @"DELETE FROM ""TicketRequiredParts"" WHERE ""Id"" = @id", ("id", s.PartB)));
        }
        finally
        {
            await CleanupAsync(s);
        }
    }

    [PostgresFact]
    public async Task Cliente_NoPuedeCrearNiTraspasarPiezasANombreDeOtro()
    {
        var s = await SeedAsync();
        try
        {
            // Se libera el par (ticket B, ítem) para que el rechazo solo pueda venir de RLS y no del índice único.
            await using (var owner = await OpenOwnerAsync())
            {
                await ExecAsync(owner, @"DELETE FROM ""TicketRequiredParts"" WHERE ""Id"" = @id", ("id", s.PartB));
            }

            await using var asA = await OpenAsAsync(isStaff: false, RlsFixture.ClientA);
            var insert = await Assert.ThrowsAsync<PostgresException>(() =>
                InsertPartAsync(asA, Guid.NewGuid(), s.TicketB, RlsFixture.ClientB, s.ItemId, 1));
            Assert.Equal("42501", insert.SqlState);

            var move = await Assert.ThrowsAsync<PostgresException>(() => ExecAsync(asA,
                @"UPDATE ""TicketRequiredParts"" SET ""ClientId"" = @c WHERE ""Id"" = @id", ("c", RlsFixture.ClientB), ("id", s.PartA)));
            Assert.Equal("42501", move.SqlState);
        }
        finally
        {
            await CleanupAsync(s);
        }
    }
}
