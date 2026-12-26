using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Toner.Application.Calendar;
using Toner.Application.Common;
using Toner.Application.Contracts;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Entities;
using Toner.Domain.Enums;
using Toner.Infrastructure.Jobs;

namespace Toner.Application.Tests.Contracts;

public class ContractExpiryTests
{
    // Miércoles 2026-12-23 10:00 hora de Bogotá (15:00Z).
    private static readonly FixedTimeProvider Today = new(new DateTimeOffset(2026, 12, 23, 15, 0, 0, TimeSpan.Zero));

    private static ContractExpiryJob Job(Toner.Infrastructure.Persistence.TonerDbContext db, TimeProvider time) =>
        new(db, Options.Create(new WorkCalendarOptions()), time, new FakeExceptionLogger(),
            NullLogger<ContractExpiryJob>.Instance, new TenantContextAccessor());

    private static async Task<Dictionary<string, ContractStatus>> SeedAsync(string dbName)
    {
        using var db = TonerTestDb.CreateContext(dbName);
        var client = TestEntities.Client();
        var contracts = new Dictionary<string, Contract>
        {
            ["terminoAyer"] = Make(client, ContractStatus.Activo, new DateTime(2026, 12, 22, 0, 0, 0, DateTimeKind.Utc)),
            ["terminaHoy"] = Make(client, ContractStatus.Activo, new DateTime(2026, 12, 23, 0, 0, 0, DateTimeKind.Utc)),
            ["sinFin"] = Make(client, ContractStatus.Activo, null),
            ["cancelado"] = Make(client, ContractStatus.Cancelado, new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc)),
        };
        db.Add(client);
        db.AddRange(contracts.Values);
        await db.SaveChangesAsync();
        return contracts.ToDictionary(kv => kv.Key, kv => kv.Value.Status);
    }

    private static Contract Make(Client client, ContractStatus status, DateTime? end)
    {
        var contract = TestEntities.Contract(client, status);
        contract.StartDate = new DateTime(2025, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        contract.EndDate = end;
        return contract;
    }

    [Fact]
    public async Task Vence_SoloLosActivosCuyaFechaDeFinYaPaso()
    {
        var dbName = Guid.NewGuid().ToString();
        await SeedAsync(dbName);

        using var run = TonerTestDb.CreateContext(dbName);
        var expired = await Job(run, Today).RunAsync();

        Assert.Equal(1, expired);
        using var check = TonerTestDb.CreateContext(dbName);
        var all = await check.Contracts.ToListAsync();
        Assert.Equal(1, all.Count(c => c.Status == ContractStatus.Vencido));
        Assert.Equal(1, all.Count(c => c.Status == ContractStatus.Cancelado)); // no se reabre ni se pisa
        Assert.Equal(2, all.Count(c => c.Status == ContractStatus.Activo));    // el que termina hoy sigue vigente todo el día
    }

    [Fact]
    public async Task CorrerloDosVeces_NoCambiaNada()
    {
        var dbName = Guid.NewGuid().ToString();
        await SeedAsync(dbName);
        using var first = TonerTestDb.CreateContext(dbName);
        await Job(first, Today).RunAsync();

        using var second = TonerTestDb.CreateContext(dbName);
        Assert.Equal(0, await Job(second, Today).RunAsync());
    }

    [Theory]
    [InlineData(ContractStatus.Activo, "2026-12-22", true)]   // fecha anterior al inicio
    [InlineData(ContractStatus.Activo, "2027-07-01", true)]   // posterior al fin
    [InlineData(ContractStatus.Activo, "2026-06-01", false)]  // dentro
    [InlineData(ContractStatus.Vencido, "2027-07-01", false)] // vencido: no bloquea al técnico
    [InlineData(ContractStatus.Cancelado, "2024-01-01", false)]
    public void LaFechaDeLaLectura_SoloSeExigeConContratoVigente(ContractStatus status, string date, bool outside)
    {
        var contract = new Contract
        {
            StartDate = new DateTime(2026, 1, 1),
            EndDate = new DateTime(2026, 12, 21),
            Status = status
        };
        // El caso "fecha anterior al inicio" usa un contrato que empieza después.
        if (date == "2026-12-22") contract.StartDate = new DateTime(2027, 1, 1);

        Assert.Equal(outside, ContractDateRule.IsOutside(contract, DateTime.Parse(date)));
    }
}
