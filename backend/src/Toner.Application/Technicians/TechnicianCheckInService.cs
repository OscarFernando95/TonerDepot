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

public class TechnicianCheckInService : ITechnicianCheckInService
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

    public async Task<TechnicianSelfStatusDto> CheckInAsync(Guid technicianId, CheckInRequest request, CancellationToken cancellationToken = default)
    {
        var technician = await _db.Technicians.FirstOrDefaultAsync(t => t.Id == technicianId, cancellationToken)
            ?? throw new NotFoundException(nameof(Technician), technicianId);

        if (technician.Status == TechnicianStatus.Ocupado)
        {
            throw new ConflictException("Ya tienes una visita en curso. Haz check-out antes de iniciar otra.");
        }

        // Un ticket reabierto ya tiene las fotos de la primera visita: esta no pide la de "antes".
        var isRevisit = false;
        if (request.ServiceTicketId.HasValue)
        {
            var ticket = await _db.ServiceTickets.FirstOrDefaultAsync(t => t.Id == request.ServiceTicketId, cancellationToken)
                ?? throw new NotFoundException(nameof(ServiceTicket), request.ServiceTicketId!.Value);

            if (ticket.TechnicianId != technicianId)
            {
                throw new ForbiddenException("Este ticket no está asignado a ti.");
            }

            if (ticket.Status is not (ServiceTicketStatus.Asignado or ServiceTicketStatus.EnProceso))
            {
                throw new ConflictException($"No puedes hacer check-in en un ticket en estado '{ticket.Status}'.");
            }

            ticket.Status = ServiceTicketStatus.EnProceso;
            isRevisit = ticket.ReopenedAt.HasValue;
        }
        else if (request.MaintenanceOrderId.HasValue)
        {
            var order = await _db.MaintenanceOrders.FirstOrDefaultAsync(o => o.Id == request.MaintenanceOrderId, cancellationToken)
                ?? throw new NotFoundException(nameof(MaintenanceOrder), request.MaintenanceOrderId!.Value);

            if (order.TechnicianId != technicianId)
            {
                throw new ForbiddenException("Esta orden no está asignada a ti.");
            }

            if (order.Status is not (MaintenanceOrderStatus.Asignada or MaintenanceOrderStatus.EnProceso))
            {
                throw new ConflictException($"No puedes hacer check-in en una orden en estado '{order.Status}'.");
            }

            order.Status = MaintenanceOrderStatus.EnProceso;
        }
        else
        {
            // Lista abierta: cualquier técnico disponible puede tomar una instalación pendiente, no hay
            // asignación previa que validar — solo que siga pendiente y que nadie más la tenga en curso.
            var asset = await _db.Assets.FirstOrDefaultAsync(a => a.Id == request.AssetId, cancellationToken)
                ?? throw new NotFoundException(nameof(Asset), request.AssetId!.Value);

            if (asset.LifecycleStatus != AssetLifecycleStatus.PendienteInstalacion)
            {
                throw new ConflictException($"No puedes hacer check-in en un activo en estado '{asset.LifecycleStatus}'.");
            }

            var alreadyInProgress = await _db.TimeLogs
                .AnyAsync(tl => tl.AssetId == asset.Id && tl.EndTime == null, cancellationToken);
            if (alreadyInProgress)
            {
                throw new ConflictException("Otro técnico ya está atendiendo esta instalación.");
            }

            // Una instalación es trabajo de campo como cualquier otro: solo dentro del horario del técnico (o sin
            // permiso, si el cliente es 24/7). Tickets y órdenes ya lo respetan al asignarse; esta lista abierta
            // no pasa por la asignación, así que el control va aquí.
            if (!await CanStartNowAsync(technicianId, asset.CurrentClientLocationId, cancellationToken))
            {
                _logger.LogInformation(
                    "Check-in de instalación rechazado por horario: técnico {TechnicianId}, activo {AssetId}", technicianId, asset.Id);
                throw new ConflictException(
                    "No puedes iniciar esta instalación ahora: estás fuera de tu horario laboral, en un día festivo o en permiso.");
            }
        }

        // Foto "antes" y ubicación. Se validan ANTES de mutar nada (misma regla que el resto del servicio).
        var isVisit = request.ServiceTicketId.HasValue || request.MaintenanceOrderId.HasValue;
        Evidence? beforePhoto = null;
        if (isVisit && (request.BeforeEvidenceId.HasValue || (_evidence.RequirePhotos && !isRevisit)))
        {
            beforePhoto = await RequireEvidenceAsync(
                request.BeforeEvidenceId, EvidenceKind.Antes, request.ServiceTicketId, request.MaintenanceOrderId,
                technician.UserId, "la foto de la falla o del estado del equipo (antes)", nameof(CheckInRequest.BeforeEvidenceId), cancellationToken);
        }

        var (siteLat, siteLon) = await GetSiteCoordinatesAsync(request.ServiceTicketId, request.MaintenanceOrderId, request.AssetId, cancellationToken);
        var checkInLocation = LocationEvaluator.Evaluate(siteLat, siteLon, request.Latitude, request.Longitude, _geo.SiteRadiusMeters);
        if (checkInLocation.Status == LocationStatus.FueraDeSitio)
        {
            _logger.LogWarning(
                "Check-in fuera de sitio: técnico {TechnicianId} a {Distance} m de la sede (radio {Radius} m)",
                technicianId, checkInLocation.DistanceMeters, _geo.SiteRadiusMeters);
        }

        technician.Status = TechnicianStatus.Ocupado;
        _db.TechnicianAvailabilities.Add(new TechnicianAvailability
        {
            TechnicianId = technicianId,
            Status = TechnicianStatus.Ocupado,
            Reason = "Check-in"
        });

        // Captura al escribir desde el padre presente (exactamente uno de los tres, ver el check
        // constraint de TimeLogs). Nullable: un check-in de instalación sobre un activo que todavía
        // no tiene sede deja el TimeLog sin cliente, y la política no se lo muestra a nadie.
        var timeLogClientId = request.ServiceTicketId.HasValue
            ? await _db.ServiceTickets.Where(t => t.Id == request.ServiceTicketId.Value)
                .Select(t => (Guid?)t.ClientId).FirstOrDefaultAsync(cancellationToken)
            : request.MaintenanceOrderId.HasValue
                ? await _db.MaintenanceOrders.Where(o => o.Id == request.MaintenanceOrderId.Value)
                    .Select(o => (Guid?)o.ClientId).FirstOrDefaultAsync(cancellationToken)
                : request.AssetId.HasValue
                    ? await GetAssetClientIdAsync(request.AssetId.Value, cancellationToken)
                    : null;

        var timeLog = new TimeLog
        {
            TechnicianId = technicianId,
            ClientId = timeLogClientId,
            ServiceTicketId = request.ServiceTicketId,
            MaintenanceOrderId = request.MaintenanceOrderId,
            AssetId = request.AssetId,
            StartTime = DateTime.UtcNow,
            CheckInLatitude = request.Latitude,
            CheckInLongitude = request.Longitude,
            CheckInAccuracyMeters = request.AccuracyMeters,
            CheckInDistanceMeters = checkInLocation.DistanceMeters,
            CheckInLocationStatus = checkInLocation.Status
        };
        _db.TimeLogs.Add(timeLog);
        if (beforePhoto is not null)
        {
            beforePhoto.TimeLogId = timeLog.Id;
        }

        await _db.SaveChangesAsync(cancellationToken);

        return await GetMyStatusAsync(technicianId, cancellationToken);
    }

    public async Task<TechnicianSelfStatusDto> CheckOutAsync(Guid technicianId, CheckOutRequest request, CancellationToken cancellationToken = default)
    {
        // Todo el cierre corre en una transacción de stock (AUDIT.md H-41): las piezas usadas bloquean su saldo desde
        // que se lee hasta el único SaveChanges, así que dos cierres simultáneos no pueden consumir la misma unidad.
        // Ante un fallo transitorio el cierre se repite entero (todo se vuelve a leer dentro); si el commit quedó en
        // duda, "el TimeLog que estaba abierto ya está cerrado" dice si se aplicó.
        Guid? closingLogId = null;
        await _stockLock.RunInStockTransactionAsync(
            ct => CloseVisitAsync(technicianId, request, id => closingLogId = id, ct),
            async ct => closingLogId is { } id && await _db.TimeLogs.AnyAsync(t => t.Id == id && t.EndTime != null, ct),
            cancellationToken);

        var status = await GetMyStatusAsync(technicianId, cancellationToken);
        // Se conserva en el DTO por compatibilidad con los clientes: ya nunca hay stock negativo que avisar.
        status.StockWarnings = Array.Empty<string>();
        return status;
    }

    private async Task CloseVisitAsync(Guid technicianId, CheckOutRequest request, Action<Guid> onClosingLog, CancellationToken cancellationToken)
    {
        var technician = await _db.Technicians.FirstOrDefaultAsync(t => t.Id == technicianId, cancellationToken)
            ?? throw new NotFoundException(nameof(Technician), technicianId);

        if (technician.Status != TechnicianStatus.Ocupado)
        {
            throw new ConflictException("No tienes una visita en curso para cerrar.");
        }

        var openLog = await _db.TimeLogs
            .Where(tl => tl.TechnicianId == technicianId && tl.EndTime == null)
            .OrderByDescending(tl => tl.StartTime)
            .FirstOrDefaultAsync(cancellationToken)
            ?? throw new ConflictException("No se encontró un registro de tiempo abierto.");
        onClosingLog(openLog.Id);

        var isInstallationCheckout = openLog.AssetId.HasValue && request.Resolved;
        var isOrderCheckout = openLog.MaintenanceOrderId.HasValue && request.Resolved;

        // Se carga el ticket completo (no solo su AssetId) porque, además del contador (opcional — no
        // toda visita correctiva implica estar frente al equipo), también puede recibir los datos
        // opcionales del equipo externo cuando no tiene Asset asociado (cliente sin contrato).
        ServiceTicket? openTicket = null;
        if (openLog.ServiceTicketId.HasValue)
        {
            openTicket = await _db.ServiceTickets.FirstOrDefaultAsync(t => t.Id == openLog.ServiceTicketId.Value, cancellationToken);
        }
        Guid? ticketAssetId = openTicket?.AssetId;

        // Se valida todo antes de mutar nada, para no dejar el check-out cerrado con datos a medias.
        // Una visita de orden que NO la resuelve también puede traer contador: debe quedar como lectura de la máquina.
        Guid? openOrderAssetId = openLog.MaintenanceOrderId.HasValue && !isOrderCheckout
            ? await _db.MaintenanceOrders.Where(o => o.Id == openLog.MaintenanceOrderId!.Value).Select(o => (Guid?)o.AssetId).FirstOrDefaultAsync(cancellationToken)
            : null;

        Guid? assetForCounterCheck = isInstallationCheckout ? openLog.AssetId
            : isOrderCheckout ? await _db.MaintenanceOrders.Where(o => o.Id == openLog.MaintenanceOrderId!.Value).Select(o => (Guid?)o.AssetId).FirstAsync(cancellationToken)
            : ticketAssetId ?? openOrderAssetId;

        if (isInstallationCheckout)
        {
            if (string.IsNullOrWhiteSpace(request.Area))
            {
                throw InvalidInput(nameof(CheckOutRequest.Area), "El área es obligatoria para completar la instalación.");
            }
            if (!request.InitialCounterValue.HasValue)
            {
                throw InvalidInput(nameof(CheckOutRequest.InitialCounterValue), "Debes ingresar el contador inicial para completar la instalación.");
            }
            if (!request.GeneralMaintenanceDone.HasValue)
            {
                throw InvalidInput(nameof(CheckOutRequest.GeneralMaintenanceDone), "Debes indicar si el activo tiene mantenimiento general realizado.");
            }
            if (!request.UnitsMaintenanceDone.HasValue)
            {
                throw InvalidInput(nameof(CheckOutRequest.UnitsMaintenanceDone), "Debes indicar si el activo tiene mantenimiento de unidades realizado o insumos nuevos.");
            }
        }
        else if (isOrderCheckout && !request.InitialCounterValue.HasValue)
        {
            throw InvalidInput(nameof(CheckOutRequest.InitialCounterValue), "Debes ingresar el contador para completar la orden de mantenimiento.");
        }

        // Cambiar o entregar tóner deja constancia del contador: sin él el consumo no se puede ligar a una lectura (BI de tóner).
        // Una pausa (cierre parcial) no exige nada.
        if (request.Resolved && !isInstallationCheckout && !request.InitialCounterValue.HasValue && request.Parts.Count > 0)
        {
            var partItemIds = request.Parts.Select(p => p.ItemId).Distinct().ToList();
            var deliversToner = await _db.InventoryItems
                .AnyAsync(i => partItemIds.Contains(i.Id) && i.Category == InventoryCategory.Toner, cancellationToken);
            if (deliversToner)
            {
                throw InvalidInput(nameof(CheckOutRequest.InitialCounterValue), "Debes ingresar el contador para registrar el cambio o la entrega de tóner.");
            }
        }

        // Visita de un ticket reabierto: no repite fotos ni firma; la prueba es el contador y su foto. Los equipos sin
        // contador (cómputo) y los no catalogados no tienen lectura que pedir.
        var isRevisit = openTicket?.ReopenedAt != null;
        var revisitNeedsCounter = isRevisit && request.Resolved && ticketAssetId.HasValue
            && await _db.Assets.AnyAsync(a => a.Id == ticketAssetId.Value && a.Type == AssetType.Impresora, cancellationToken);
        if (revisitNeedsCounter && !request.InitialCounterValue.HasValue)
        {
            throw InvalidInput(nameof(CheckOutRequest.InitialCounterValue), "Debes ingresar el contador para cerrar un ticket reabierto.");
        }

        // Piezas obligatorias que el personal fijó en el ticket: no se puede resolver sin registrarlas. Una pausa no las exige.
        if (request.Resolved && openTicket is not null)
        {
            var required = await _db.TicketRequiredParts
                .Where(p => p.ServiceTicketId == openTicket.Id)
                .Select(p => new { p.InventoryItemId, p.Quantity, p.InventoryItem.Name })
                .ToListAsync(cancellationToken);
            var missing = required
                .Where(r => request.Parts.Where(p => p.ItemId == r.InventoryItemId).Sum(p => p.Quantity) < r.Quantity)
                .Select(r => r.Quantity > 1 ? $"{r.Name} (x{r.Quantity})" : r.Name)
                .ToList();
            if (missing.Count > 0)
            {
                throw InvalidInput(nameof(CheckOutRequest.Parts),
                    $"Falta registrar las piezas obligatorias de este ticket: {string.Join(", ", missing)}. Si no aplican, el coordinador debe quitarlas del ticket.");
            }
        }

        if (assetForCounterCheck.HasValue && request.InitialCounterValue.HasValue)
        {
            var lastReading = await _db.MeterReadings
                .Where(m => m.AssetId == assetForCounterCheck.Value)
                .OrderByDescending(m => m.ReadingDate)
                .FirstOrDefaultAsync(cancellationToken);

            if (lastReading is not null && request.InitialCounterValue.Value < lastReading.CounterValue)
            {
                throw InvalidInput(nameof(CheckOutRequest.InitialCounterValue),
                    $"La lectura ({request.InitialCounterValue.Value}) no puede ser menor a la última registrada ({lastReading.CounterValue}).");
            }

            // Misma fecha efectiva que se va a guardar en el MeterReading más abajo (request.InitialCounterDate
            // ?? DateTime.UtcNow) — si se valida solo cuando el técnico manda fecha explícita, dejar el campo
            // vacío se cuela sin chequeo aunque igual quede fechado hoy.
            await EnsureCounterDateWithinContractAsync(
                assetForCounterCheck.Value, request.InitialCounterDate ?? DateTime.UtcNow, cancellationToken);
        }

        // Foto "después": obligatoria al resolver un ticket u orden. Se valida antes de mutar nada.
        var isVisitCheckout = openLog.ServiceTicketId.HasValue || openLog.MaintenanceOrderId.HasValue;
        Evidence? afterPhoto = null;
        if (isVisitCheckout && ((request.Resolved && _evidence.RequirePhotos && !isRevisit) || request.AfterEvidenceId.HasValue))
        {
            afterPhoto = await RequireEvidenceAsync(
                request.AfterEvidenceId, EvidenceKind.Despues, openLog.ServiceTicketId, openLog.MaintenanceOrderId,
                technician.UserId, "la foto del resultado (después)", nameof(CheckOutRequest.AfterEvidenceId), cancellationToken);
        }

        // Firma del cliente: obligatoria al resolver un ticket, una orden o una instalación (no en pausas). Si llega en una pausa
        // igual se ata. En una instalación la evidencia cuelga del activo. Se valida antes de mutar nada.
        Evidence? signature = null;
        var signatureAssetId = isVisitCheckout ? null : openLog.AssetId;
        if ((isVisitCheckout || openLog.AssetId.HasValue) && ((request.Resolved && _evidence.RequireSignature && !isRevisit) || request.SignatureEvidenceId.HasValue))
        {
            signature = await RequireEvidenceAsync(
                request.SignatureEvidenceId, EvidenceKind.Firma, openLog.ServiceTicketId, openLog.MaintenanceOrderId,
                technician.UserId, "la firma del cliente", nameof(CheckOutRequest.SignatureEvidenceId), cancellationToken,
                action: "recoger", retake: "Pídele al cliente que firme de nuevo.", assetId: signatureAssetId);
        }

        // Foto del contador: si la visita (ticket u orden) registra una lectura, debe venir con su foto. Las
        // instalaciones no entran: no tienen ticket/orden al que atar evidencia (ver CheckIn).
        // Obligatoria con equipo bajo contrato (órdenes siempre; tickets solo si el activo tiene contrato vigente).
        // En un ticket de cliente sin contrato —con o sin activo catalogado— es opcional: si llega, se ata igual.
        // La instalación también la exige: su foto del contador cuelga del activo, como la firma.
        var counterPhotoRequired = request.InitialCounterValue.HasValue
            && (isInstallationCheckout || isOrderCheckout || revisitNeedsCounter || (ticketAssetId.HasValue && await IsUnderActiveContractAsync(ticketAssetId.Value, cancellationToken)));
        Evidence? counterPhoto = null;
        if ((isVisitCheckout || openLog.AssetId.HasValue) && ((counterPhotoRequired && _evidence.RequirePhotos) || request.CounterEvidenceId.HasValue))
        {
            counterPhoto = await RequireEvidenceAsync(
                request.CounterEvidenceId, EvidenceKind.Contador, openLog.ServiceTicketId, openLog.MaintenanceOrderId,
                technician.UserId, "la foto del contador", nameof(CheckOutRequest.CounterEvidenceId), cancellationToken,
                assetId: signatureAssetId);
        }

        // Piezas usadas: solo en tickets y órdenes. Se descuentan del inventario de la zona del equipo dentro del mismo
        // SaveChanges del cierre; si alguna no tiene saldo, el cierre se rechaza entero (AUDIT.md H-41).
        if (request.Parts.Count > 0)
        {
            if (!isVisitCheckout)
            {
                throw InvalidInput(nameof(CheckOutRequest.Parts), "Las piezas usadas solo se registran al cerrar un ticket o una orden de mantenimiento.");
            }

            Guid? partsClientId, partsAssetId;
            if (openTicket is not null)
            {
                partsClientId = openTicket.ClientId;
                partsAssetId = openTicket.AssetId;
            }
            else
            {
                var order = await _db.MaintenanceOrders.Where(o => o.Id == openLog.MaintenanceOrderId!.Value)
                    .Select(o => new { o.ClientId, o.AssetId }).FirstAsync(cancellationToken);
                partsClientId = order.ClientId;
                partsAssetId = order.AssetId;
            }

            await _consumption.PrepareVisitConsumptionAsync(
                new VisitConsumption(partsClientId, partsAssetId, openLog.MaintenanceOrderId, openLog.ServiceTicketId, openLog.Id, request.InitialCounterValue, technician.UserId),
                request.Parts.ToList(),
                cancellationToken);
        }

        var (siteLat, siteLon) = await GetSiteCoordinatesAsync(openLog.ServiceTicketId, openLog.MaintenanceOrderId, openLog.AssetId, cancellationToken);
        var checkOutLocation = LocationEvaluator.Evaluate(siteLat, siteLon, request.Latitude, request.Longitude, _geo.SiteRadiusMeters);
        if (checkOutLocation.Status == LocationStatus.FueraDeSitio)
        {
            _logger.LogWarning(
                "Check-out fuera de sitio: técnico {TechnicianId} a {Distance} m de la sede (radio {Radius} m)",
                technicianId, checkOutLocation.DistanceMeters, _geo.SiteRadiusMeters);
        }

        openLog.EndTime = DateTime.UtcNow;
        openLog.Notes = request.Notes?.Trim();
        openLog.CheckOutLatitude = request.Latitude;
        openLog.CheckOutLongitude = request.Longitude;
        openLog.CheckOutAccuracyMeters = request.AccuracyMeters;
        openLog.CheckOutDistanceMeters = checkOutLocation.DistanceMeters;
        openLog.CheckOutLocationStatus = checkOutLocation.Status;
        if (afterPhoto is not null)
        {
            afterPhoto.TimeLogId = openLog.Id;
        }
        if (counterPhoto is not null)
        {
            counterPhoto.TimeLogId = openLog.Id;
        }
        if (signature is not null)
        {
            signature.TimeLogId = openLog.Id;
        }

        technician.Status = TechnicianStatus.Disponible;
        _db.TechnicianAvailabilities.Add(new TechnicianAvailability
        {
            TechnicianId = technicianId,
            Status = TechnicianStatus.Disponible,
            Reason = "Check-out"
        });

        if (isInstallationCheckout)
        {
            await _assetService.PrepareStatusChangeAsync(
                openLog.AssetId!.Value,
                new ChangeAssetStatusRequest
                {
                    NewStatus = nameof(AssetLifecycleStatus.Instalado),
                    Area = request.Area,
                    Notes = $"Instalación confirmada por técnico. General: {(request.GeneralMaintenanceDone!.Value ? "realizado" : "pendiente")}. " +
                        $"Unidades: {(request.UnitsMaintenanceDone!.Value ? "realizado" : "insumos nuevos")}." +
                        (string.IsNullOrWhiteSpace(request.Notes) ? string.Empty : $" Notas del técnico: {request.Notes.Trim()}")
                },
                technician.UserId,
                cancellationToken);

            // El técnico que instala un activo queda vinculado a él: es lo que gobierna qué ve en
            // "Lectura de contadores". Idempotente (índice único TechnicianId+AssetId) y dentro del
            // único SaveChanges de abajo, así que no queda el check-out cerrado sin el vínculo. Si
            // PrepareStatusChangeAsync ya dejó el vínculo por zona en el ChangeTracker, se reutiliza.
            await TechnicianAssetLinks.EnsureManualAsync(_db, technicianId, openLog.AssetId.Value, cancellationToken);

            var counterDate = request.InitialCounterDate ?? DateTime.UtcNow;
            _db.MeterReadings.Add(new MeterReading
            {
                AssetId = openLog.AssetId.Value,
                ClientId = await GetAssetClientIdAsync(openLog.AssetId.Value, cancellationToken),
                ReadingDate = counterDate,
                CounterValue = request.InitialCounterValue!.Value,
                RegisteredByUserId = technician.UserId
            });

            var activeContractId = await _db.ContractAssets
                .Where(ca => ca.AssetId == openLog.AssetId.Value && ca.EndDate == null)
                .Select(ca => (Guid?)ca.ContractId)
                .FirstOrDefaultAsync(cancellationToken);

            if (activeContractId.HasValue)
            {
                await _scheduleEngine.UpsertForInstallationAsync(
                    openLog.AssetId.Value,
                    activeContractId.Value,
                    request.InitialCounterValue.Value,
                    counterDate,
                    request.GeneralMaintenanceDone!.Value,
                    request.UnitsMaintenanceDone!.Value,
                    request.ExistingConsumablesPrints,
                    cancellationToken);
            }
        }
        MaintenanceOrder? orderFromTicketReading = null;
        var visitReadingAssetId = ticketAssetId ?? openOrderAssetId;
        if (!isInstallationCheckout && visitReadingAssetId.HasValue && request.InitialCounterValue.HasValue)
        {
            var counterDate = request.InitialCounterDate ?? DateTime.UtcNow;
            _db.MeterReadings.Add(new MeterReading
            {
                AssetId = visitReadingAssetId.Value,
                ClientId = await GetAssetClientIdAsync(visitReadingAssetId.Value, cancellationToken),
                ReadingDate = counterDate,
                CounterValue = request.InitialCounterValue!.Value,
                RegisteredByUserId = technician.UserId
            });

            orderFromTicketReading = await _scheduleEngine.EvaluateAsync(
                visitReadingAssetId.Value, request.InitialCounterValue.Value, counterDate, cancellationToken);
        }

        // Totalmente opcional y solo aplica a tickets sin Asset (cliente sin contrato) — no se exige
        // ningún dato, el técnico deja constancia de lo que alcanzó a identificar del equipo.
        if (openTicket is not null && openTicket.AssetId is null)
        {
            if (request.ExternalAssetBrand is not null) openTicket.ExternalAssetBrand = request.ExternalAssetBrand.Trim();
            if (request.ExternalAssetModel is not null) openTicket.ExternalAssetModel = request.ExternalAssetModel.Trim();
            if (request.ExternalAssetCounter is not null) openTicket.ExternalAssetCounter = request.ExternalAssetCounter;
        }

        if (orderFromTicketReading is not null)
        {
            await _assignmentEngine.AssignMaintenanceOrderAsync(orderFromTicketReading, cancellationToken);
        }

        // El check-out solo cierra la visita; marcar Resuelto/Completada reutiliza la misma lógica
        // (y efectos secundarios, como el recálculo del cronograma) que usan los endpoints manuales de
        // Staff — pero en su variante que NO guarda, para que todo caiga en el único SaveChanges de
        // abajo.
        if (request.Resolved)
        {
            if (openLog.ServiceTicketId.HasValue)
            {
                await _ticketService.PrepareStatusChangeAsync(openLog.ServiceTicketId.Value, nameof(ServiceTicketStatus.Resuelto), cancellationToken);
            }
            else if (openLog.MaintenanceOrderId.HasValue)
            {
                await _orderService.PrepareCompleteAsync(
                    openLog.MaintenanceOrderId.Value,
                    new CompleteMaintenanceOrderRequest
                    {
                        CounterValue = request.InitialCounterValue!.Value,
                        ReadingDate = request.InitialCounterDate
                    },
                    technician.UserId,
                    cancellationToken);
            }
        }

        // ÚNICO punto de persistencia de todo el check-out: cierre del TimeLog, técnico a Disponible,
        // lectura de contador, cronograma, asignación de la orden generada y el cierre del
        // ticket/orden. Antes eran hasta tres commits sucesivos; si el último fallaba, la visita
        // quedaba cerrada y el técnico Disponible pero el ticket seguía EnProceso — y el reintento
        // natural (volver a hacer check-in, que EnProceso permite) grababa una MeterReading
        // DUPLICADA, que corrompe tanto los umbrales de mantenimiento como el promedio de impresiones
        // por mes del contrato (CODE_QUALITY_AUDIT.md hallazgo #8).
        await _db.SaveChangesAsync(cancellationToken);
    }

    // El ClientId denormalizado de las tablas de fase 3b se captura al escribir. En este servicio el
    // origen es siempre el activo, del que solo se tiene el id — de ahí esta consulta puntual por PK.
    // Devuelve null si el activo está en bodega: esa fila no pertenece a ningún cliente y la política
    // RLS no se la muestra a nadie (fail-closed).
    // Coordenadas de la sede de la visita: la del ticket, o la sede actual del activo (órdenes e instalaciones).
    private async Task<(double? Latitude, double? Longitude)> GetSiteCoordinatesAsync(
        Guid? serviceTicketId, Guid? maintenanceOrderId, Guid? assetId, CancellationToken cancellationToken)
    {
        if (serviceTicketId.HasValue)
        {
            var site = await _db.ServiceTickets.Where(t => t.Id == serviceTicketId.Value)
                .Select(t => new { t.ClientLocation.Latitude, t.ClientLocation.Longitude }).FirstOrDefaultAsync(cancellationToken);
            return (site?.Latitude, site?.Longitude);
        }

        var resolvedAssetId = assetId;
        if (maintenanceOrderId.HasValue)
        {
            resolvedAssetId = await _db.MaintenanceOrders.Where(o => o.Id == maintenanceOrderId.Value)
                .Select(o => (Guid?)o.AssetId).FirstOrDefaultAsync(cancellationToken);
        }

        if (!resolvedAssetId.HasValue)
        {
            return (null, null);
        }

        var assetSite = await _db.Assets.Where(a => a.Id == resolvedAssetId.Value && a.CurrentClientLocation != null)
            .Select(a => new { a.CurrentClientLocation!.Latitude, a.CurrentClientLocation.Longitude }).FirstOrDefaultAsync(cancellationToken);
        return (assetSite?.Latitude, assetSite?.Longitude);
    }

    // La evidencia (foto o firma) debe existir, ser de este técnico, del tipo esperado, del mismo ticket/orden y no estar ya
    // atada a otro check-in/out (no se reutiliza). `action`/`retake` ajustan el texto de los errores (tomar la foto / recoger la firma).
    private async Task<Evidence> RequireEvidenceAsync(
        Guid? evidenceId, EvidenceKind kind, Guid? serviceTicketId, Guid? maintenanceOrderId, Guid uploaderUserId,
        string description, string property, CancellationToken cancellationToken,
        string action = "tomar", string retake = "Vuelve a tomarla.", Guid? assetId = null)
    {
        if (!evidenceId.HasValue)
        {
            throw InvalidInput(property, $"Debes {action} {description} antes de continuar.");
        }

        var evidence = await _db.Evidences.FirstOrDefaultAsync(e => e.Id == evidenceId.Value, cancellationToken)
            ?? throw InvalidInput(property, $"No se encontró {description}. {retake}");

        if (evidence.UploadedByUserId != uploaderUserId
            || evidence.Kind != kind
            || evidence.ServiceTicketId != serviceTicketId
            || evidence.MaintenanceOrderId != maintenanceOrderId
            || evidence.AssetId != assetId)
        {
            throw InvalidInput(property, $"La evidencia enviada no corresponde a {description} de esta visita.");
        }

        if (evidence.TimeLogId.HasValue)
        {
            throw new ConflictException("Esa evidencia ya se usó en otra visita. Vuelve a capturarla.");
        }

        return evidence;
    }

    private Task<bool> IsUnderActiveContractAsync(Guid assetId, CancellationToken cancellationToken) =>
        _db.ContractAssets.AnyAsync(
            ca => ca.AssetId == assetId && ca.EndDate == null && ca.Contract.Status == ContractStatus.Activo, cancellationToken);

    private Task<Guid?> GetAssetClientIdAsync(Guid assetId, CancellationToken cancellationToken) =>
        _db.Assets.Where(a => a.Id == assetId).Select(a => a.ClientId).FirstOrDefaultAsync(cancellationToken);

    // La fecha de lectura de un check-out (instalación, orden o ticket) no puede caer fuera de la
    // vigencia del contrato que cubre ese activo — de lo contrario queda un registro que contradice el
    // contrato mismo (ej. una "instalación" fechada antes de que el contrato exista). El caller siempre
    // pasa la fecha EFECTIVA (request.InitialCounterDate ?? DateTime.UtcNow), así que dejar el campo de
    // fecha vacío no evade esta regla. Si el activo no tiene un contrato activo vinculado, no hay nada
    // que validar aquí.
    private async Task EnsureCounterDateWithinContractAsync(Guid assetId, DateTime counterDate, CancellationToken cancellationToken)
    {
        var contractId = await _db.ContractAssets
            .Where(ca => ca.AssetId == assetId && ca.EndDate == null)
            .Select(ca => (Guid?)ca.ContractId)
            .FirstOrDefaultAsync(cancellationToken);
        if (!contractId.HasValue) return;

        var contract = await _db.Contracts.FirstOrDefaultAsync(c => c.Id == contractId.Value, cancellationToken);
        if (contract is null) return;

        if (ContractDateRule.IsOutside(contract, counterDate))
        {
            var rango = contract.EndDate.HasValue
                ? $"entre el {contract.StartDate:dd/MM/yyyy} y el {contract.EndDate.Value:dd/MM/yyyy}"
                : $"a partir del {contract.StartDate:dd/MM/yyyy}";
            throw InvalidInput(nameof(CheckOutRequest.InitialCounterDate), $"La fecha de la lectura debe estar {rango}, según la vigencia del contrato de este cliente.");
        }
    }

    // Entrada del técnico inválida o incompleta (falta un dato, una foto, un contador menor al anterior...): es
    // un 400 con el campo señalado, no un 409. Los 409 quedan para conflictos de ESTADO — visita ya en curso,
    // ticket en otro estado, otro técnico atendiendo, foto ya usada (AUDIT.md H-37).
    private static ValidationException InvalidInput(string property, string message) =>
        new(new[] { new ValidationFailure(property, message) });
}
