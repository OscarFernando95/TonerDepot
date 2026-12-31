using Toner.Application.Contracts;
using FluentValidation;
using FluentValidation.Results;
using Toner.Application.Geo;
using Toner.Application.Inventory;
using Toner.Application.Evidences;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.Logging;
using Microsoft.EntityFrameworkCore;
using Toner.Application.Assets;
using Toner.Application.Assets.Dtos;
using Toner.Application.Assignment;
using Toner.Application.Calendar;
using Toner.Application.Common;
using Toner.Application.Common.Paging;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Interfaces;
using Toner.Application.Maintenance;
using Toner.Application.Maintenance.Dtos;
using Toner.Application.Technicians.Dtos;
using Toner.Application.Tickets;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Technicians;

public partial class TechnicianCheckInService : ITechnicianCheckInService
{
    private readonly IApplicationDbContext _db;
    private readonly IServiceTicketService _ticketService;
    private readonly IMaintenanceOrderService _orderService;
    private readonly IAssetService _assetService;
    private readonly IMaintenanceScheduleEngine _scheduleEngine;
    private readonly IAssignmentEngine _assignmentEngine;
    private readonly GeoOptions _geo;
    private readonly EvidenceOptions _evidence;
    private readonly IInventoryConsumptionService _consumption;
    private readonly IStockLock _stockLock;
    private readonly IWorkCalendarService _calendar;
    private readonly TimeProvider _time;
    private readonly ILogger<TechnicianCheckInService> _logger;

    public TechnicianCheckInService(
        IApplicationDbContext db,
        IServiceTicketService ticketService,
        IMaintenanceOrderService orderService,
        IAssetService assetService,
        IMaintenanceScheduleEngine scheduleEngine,
        IAssignmentEngine assignmentEngine,
        IOptions<GeoOptions> geo,
        IOptions<EvidenceOptions> evidence,
        IWorkCalendarService calendar,
        TimeProvider time,
        IInventoryConsumptionService consumption,
        IStockLock stockLock,
        ILogger<TechnicianCheckInService> logger)
    {
        _calendar = calendar;
        _time = time;
        _consumption = consumption;
        _stockLock = stockLock;
        _geo = geo.Value;
        _evidence = evidence.Value;
        _logger = logger;
        _db = db;
        _ticketService = ticketService;
        _orderService = orderService;
        _assetService = assetService;
        _scheduleEngine = scheduleEngine;
        _assignmentEngine = assignmentEngine;
    }

    public async Task<TechnicianSelfStatusDto> GetMyStatusAsync(Guid technicianId, CancellationToken cancellationToken = default)
    {
        var technician = await _db.Technicians.FirstOrDefaultAsync(t => t.Id == technicianId, cancellationToken)
            ?? throw new NotFoundException(nameof(Technician), technicianId);

        var openLog = await _db.TimeLogs
            .Where(tl => tl.TechnicianId == technicianId && tl.EndTime == null)
            .OrderByDescending(tl => tl.StartTime)
            .FirstOrDefaultAsync(cancellationToken);

        return new TechnicianSelfStatusDto
        {
            TechnicianId = technicianId,
            Status = technician.Status.ToString(),
            ActiveServiceTicketId = openLog?.ServiceTicketId,
            ActiveMaintenanceOrderId = openLog?.MaintenanceOrderId,
            ActiveAssetInstallationId = openLog?.AssetId,
            CheckedInAt = openLog?.StartTime
        };
    }

    public async Task<PagedResult<PendingInstallationDto>> ListPendingInstallationsAsync(
        Guid technicianId, int? page, int? pageSize, CancellationToken cancellationToken = default)
    {
        var result = await _assetService.ListPendingInstallationsAsync(technicianId, page, pageSize, cancellationToken);
        if (result.Items.Count == 0)
        {
            return result;
        }

        var now = _time.GetUtcNow().UtcDateTime;
        var calendar = await _calendar.LoadAsync(new[] { technicianId }, now, now.AddMinutes(1), cancellationToken);
        var clientIds = result.Items.Select(p => p.ClientId).Distinct().ToList();
        var coverageByClient = await _db.Clients
            .Where(c => clientIds.Contains(c.Id))
            .Select(c => new { c.Id, c.SupportCoverage })
            .ToDictionaryAsync(c => c.Id, c => c.SupportCoverage, cancellationToken);

        foreach (var item in result.Items)
        {
            var coverage = coverageByClient.GetValueOrDefault(item.ClientId, SupportCoverage.HorarioOficina);
            item.CanStartNow = calendar.IsAssignable(technicianId, coverage, now);
        }

        return result;
    }

    private async Task<bool> CanStartNowAsync(Guid technicianId, Guid? clientLocationId, CancellationToken cancellationToken)
    {
        var coverage = clientLocationId.HasValue
            ? await _db.ClientLocations
                .Where(l => l.Id == clientLocationId.Value)
                .Select(l => l.Client.SupportCoverage)
                .FirstOrDefaultAsync(cancellationToken)
            : SupportCoverage.HorarioOficina;

        var now = _time.GetUtcNow().UtcDateTime;
        var calendar = await _calendar.LoadAsync(new[] { technicianId }, now, now.AddMinutes(1), cancellationToken);
        return calendar.IsAssignable(technicianId, coverage, now);
    }

    public async Task<MaintenanceOrderDto> StartMaintenanceAsync(
        Guid technicianId, StartSelfMaintenanceRequest request, CancellationToken cancellationToken = default)
    {
        var plannedAt = request.PlannedAt?.ToUniversalTime();

        var technician = await _db.Technicians.FirstOrDefaultAsync(t => t.Id == technicianId, cancellationToken)
            ?? throw new NotFoundException(nameof(Technician), technicianId);

        // Programarlo para después no ocupa al técnico hoy: solo empezarlo ahora exige estar libre.
        if (plannedAt is null && technician.Status == TechnicianStatus.Ocupado)
        {
            throw new ConflictException("Ya tienes una visita en curso. Haz check-out antes de iniciar otra.");
        }

        var asset = await _db.Assets
            .Where(a => a.Id == request.AssetId)
            .Select(a => new
            {
                a.CurrentClientLocationId,
                CityId = a.CurrentClientLocation != null ? (Guid?)a.CurrentClientLocation.CityId : null,
                Linked = a.TechnicianAssets.Any(ta => ta.TechnicianId == technicianId)
            })
            .FirstOrDefaultAsync(cancellationToken)
            ?? throw new NotFoundException(nameof(Asset), request.AssetId);

        // Mismo alcance que ve en "Lectura de contadores": los equipos de las ciudades que cubre o los que un admin le
        // vinculó a mano. Sin esto cualquier técnico podría abrir órdenes sobre equipos de cualquier cliente.
        var inCoverage = asset.CityId.HasValue
            && await _db.CoveredCityIds(technicianId).AnyAsync(id => id == asset.CityId.Value, cancellationToken);
        if (!inCoverage && !asset.Linked)
        {
            _logger.LogWarning(
                "Mantenimiento propio rechazado por alcance: técnico {TechnicianId}, activo {AssetId}", technicianId, request.AssetId);
            throw new ForbiddenException("Este equipo no está en tu zona de cobertura ni vinculado a ti.");
        }

        // Es trabajo de campo que no pasó por el motor de asignación (que es quien respeta horario, festivos y
        // permisos), así que el control va aquí — igual que en la lista abierta de instalaciones.
        // Si lo deja programado, el horario se exige cuando haga el check-in, no ahora.
        if (plannedAt is null && !await CanStartNowAsync(technicianId, asset.CurrentClientLocationId, cancellationToken))
        {
            _logger.LogInformation(
                "Mantenimiento propio rechazado por horario: técnico {TechnicianId}, activo {AssetId}", technicianId, request.AssetId);
            throw new ConflictException(
                "No puedes iniciar este mantenimiento ahora: estás fuera de tu horario laboral, en un día festivo o en permiso.");
        }

        // Valida el equipo y crea la orden sin guardar; asignarla y persistirla va en UN solo SaveChanges. Así nunca
        // existe una orden Pendiente sin técnico que el job de reasignación pueda recoger y darle a otro.
        var order = await _orderService.PrepareManualAsync(request, technician.UserId, cancellationToken);
        order.TechnicianId = technicianId;
        order.Status = MaintenanceOrderStatus.Asignada;
        _db.AssignmentHistories.Add(new AssignmentHistory
        {
            MaintenanceOrderId = order.Id,
            TechnicianId = technicianId,
            AssignedByUserId = technician.UserId,
            AssignmentType = AssignmentType.IniciadaPorTecnico
        });

        if (plannedAt is not null)
        {
            _orderService.ApplySchedule(order, technician.UserId, plannedAt.Value);
        }

        await _db.SaveChangesAsync(cancellationToken);

        _logger.LogInformation(
            "Mantenimiento propio {Mode}: técnico {TechnicianId}, activo {AssetId}, orden {OrderId} (general {General}, unidades {Units}, insumos {Consumables})",
            plannedAt is null ? "iniciado" : "programado", technicianId, request.AssetId, order.Id, order.IncludesGeneral, order.IncludesUnits, order.IncludesConsumables);

        return await _orderService.GetByIdAsync(
            new RequestingUser(technician.UserId, RoleNames.Tecnico, null, technicianId), order.Id, cancellationToken);
    }
}
