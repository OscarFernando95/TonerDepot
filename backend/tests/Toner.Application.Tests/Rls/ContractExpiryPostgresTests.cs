using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Toner.Application.Calendar;
using Toner.Application.Common;
using Toner.Application.Tests.TestSupport;
using Toner.Domain.Entities;
using Toner.Domain.Enums;
using Toner.Infrastructure.Jobs;
using Toner.Infrastructure.Persistence;

namespace Toner.Application.Tests.Rls;

// El job de vencimiento corre contra Postgres real con el rol de la aplicación: la comparación de fechas se traduce a SQL
// (timestamptz) y ahí no vale cualquier DateTime — con una base en memoria esto pasaba sin probar nada.
[Collection(nameof(RlsFixtureCollection))]
public class ContractExpiryPostgresTests
{
    private readonly RlsFixture _fixture;

    public ContractExpiryPostgresTests(RlsFixture fixture) => _fixture = fixture;

    private static TonerDbContext OwnerContext() =>
        new(new DbContextOptionsBuilder<TonerDbContext>().UseNpgsql(PostgresFactAttribute.OwnerConnectionString).Options);

    [PostgresFact]
    public async Task Job_VenceElContratoTerminado_YNoToca_ElQueTerminaHoy()
    {
        await _fixture.EnsureSeededAsync();
        var ended = Guid.NewGuid();
        var endsToday = Guid.NewGuid();
        // Miércoles 2026-12-23 10:00 hora de Bogotá.
        var now = new FixedTimeProvider(new DateTimeOffset(2026, 12, 23, 15, 0, 0, TimeSpan.Zero));
        try
        {
            await using (var owner = OwnerContext())
            {
                owner.Contracts.AddRange(
                    new Contract { Id = ended, ClientId = RlsFixture.ClientA, StartDate = new DateTime(2025, 1, 1, 0, 0, 0, DateTimeKind.Utc), EndDate = new DateTime(2026, 12, 22, 0, 0, 0, DateTimeKind.Utc), Status = ContractStatus.Activo },
                    new Contract { Id = endsToday, ClientId = RlsFixture.ClientA, StartDate = new DateTime(2025, 1, 1, 0, 0, 0, DateTimeKind.Utc), EndDate = new DateTime(2026, 12, 23, 0, 0, 0, DateTimeKind.Utc), Status = ContractStatus.Activo });
                await owner.SaveChangesAsync();
            }

            var tenant = new TenantContextAccessor();
            await using (var app = new TonerDbContext(new DbContextOptionsBuilder<TonerDbContext>()
                .UseNpgsql(PostgresFactAttribute.ConnectionString)
                .AddInterceptors(new TenantContextInterceptor(tenant))
                .Options))
            {
                var job = new ContractExpiryJob(app, Options.Create(new WorkCalendarOptions()), now, new FakeExceptionLogger(),
                    NullLogger<ContractExpiryJob>.Instance, tenant);
                Assert.True(await job.RunAsync() >= 1);
            }

            await using var check = OwnerContext();
            Assert.Equal(ContractStatus.Vencido, (await check.Contracts.SingleAsync(c => c.Id == ended)).Status);
            Assert.Equal(ContractStatus.Activo, (await check.Contracts.SingleAsync(c => c.Id == endsToday)).Status);
        }
        finally
        {
            await using var cleanup = OwnerContext();
            await cleanup.Database.ExecuteSqlRawAsync("DELETE FROM \"Contracts\" WHERE \"Id\" = ANY({0})", new[] { ended, endsToday });
        }
    }
}
