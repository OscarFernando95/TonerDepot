using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using Toner.Application.Calendar;
using Toner.Application.Common.Interfaces;
using Toner.Domain.Enums;

namespace Toner.Infrastructure.Jobs;

// Job recurrente (Hangfire): pasa a "Vencido" los contratos Activos cuya fecha de fin ya pasó. Solo cambia el estado:
// los equipos siguen vinculados y los cronogramas siguen como estaban; qué hacer con ellos lo decide el staff (el panel
// de inicio lista los contratos vencidos que todavía tienen equipos vinculados).
public class ContractExpiryJob
{
    private readonly IApplicationDbContext _db;
    private readonly WorkCalendarOptions _calendar;
    private readonly TimeProvider _time;
    private readonly IExceptionLogger _exceptionLogger;
    private readonly ILogger<ContractExpiryJob> _logger;
    private readonly ITenantContextAccessor _tenantContextAccessor;

    public ContractExpiryJob(
        IApplicationDbContext db,
        IOptions<WorkCalendarOptions> calendar,
        TimeProvider time,
        IExceptionLogger exceptionLogger,
        ILogger<ContractExpiryJob> logger,
        ITenantContextAccessor tenantContextAccessor)
    {
        _db = db;
        _calendar = calendar.Value;
        _time = time;
        _exceptionLogger = exceptionLogger;
        _logger = logger;
        _tenantContextAccessor = tenantContextAccessor;
    }

    public async Task<int> RunAsync(CancellationToken cancellationToken = default)
    {
        // Recorre los contratos de TODOS los clientes y corre fuera de una request: contexto de staff explícito.
        using var tenantScope = _tenantContextAccessor.Push(() => TenantContext.Staff);

        try
        {
            return await ExpireAsync(cancellationToken);
        }
        catch (Exception ex)
        {
            await _exceptionLogger.LogAsync(
                source: $"Jobs.{nameof(ContractExpiryJob)}",
                exception: ex,
                cancellationToken: CancellationToken.None);

            throw; // Hangfire debe seguir viendo la excepción para aplicar su política de reintentos.
        }
    }

    private async Task<int> ExpireAsync(CancellationToken cancellationToken)
    {
        // "Hoy" es la fecha de la empresa, no la de UTC: un contrato que termina el día 23 vence al empezar el 24 en Bogotá.
        var timeZone = TimeZoneInfo.FindSystemTimeZoneById(_calendar.TimeZoneId);
        var localToday = TimeZoneInfo.ConvertTime(_time.GetUtcNow(), timeZone).Date;

        // Npgsql rechaza una fecha sin zona (Kind=Unspecified) contra una columna con zona horaria: se pasa como UTC a la
        // medianoche de ese día, que es como se guardan las fechas de fin y como se compara su parte de fecha.
        var today = DateTime.SpecifyKind(localToday, DateTimeKind.Utc);

        var expired = await _db.Contracts
            .Where(c => c.Status == ContractStatus.Activo && c.EndDate != null && c.EndDate.Value.Date < today)
            .ToListAsync(cancellationToken);

        foreach (var contract in expired)
        {
            contract.Status = ContractStatus.Vencido;
        }

        if (expired.Count > 0)
        {
            await _db.SaveChangesAsync(cancellationToken);
            _logger.LogInformation("Contratos vencidos por fecha: {Count}", expired.Count);
        }

        return expired.Count;
    }
}
