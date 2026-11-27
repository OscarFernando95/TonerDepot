using Toner.Domain.Enums;
using Toner.Application.Evidences.Dtos;
using Toner.Application.Evidences;
using System.Security.Claims;
using Toner.Application.Common.Paging;
using FluentValidation;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Toner.Application.Assets;
using Toner.Application.Assets.Dtos;
using Toner.Application.Common.Exceptions;
using Toner.Application.Maintenance;
using Toner.Application.Maintenance.Dtos;
using Toner.Application.Technicians;
using Toner.Application.Technicians.Dtos;
using Toner.Application.Tickets;
using Toner.Application.Tickets.Dtos;
using Toner.Domain.Common;

using Toner.Api.Middleware;

namespace Toner.Api.Controllers;

// Autoservicio del propio técnico: check-in/check-out. Deliberadamente en un controller aparte de
// TechniciansController (que es solo-Staff) para no mezclar roles en [Authorize(Roles=)] de clase y
// método — ASP.NET Core combina ambos con AND, no que el de método reemplace al de clase.
[ApiController]
[Route("api/technicians/me")]
[Authorize(Roles = RoleNames.Tecnico)]
public class TechnicianSelfServiceController : ControllerBase
{
    private readonly ITechnicianCheckInService _checkInService;
    private readonly IValidator<CheckInRequest> _checkInValidator;
    private readonly IValidator<CheckOutRequest> _checkOutValidator;
    private readonly IValidator<StartSelfMaintenanceRequest> _startMaintenanceValidator;
    private readonly IAssetService _assetService;
    private readonly IMaintenanceOrderService _maintenanceOrderService;
    private readonly IMaintenanceScheduleService _maintenanceScheduleService;
    private readonly IServiceTicketService _serviceTicketService;
    private readonly IEvidenceService _evidenceService;
    private readonly ITechnicianHomeService _homeService;
    private readonly IValidator<ScheduleMaintenanceOrderRequest> _scheduleValidator;

    public TechnicianSelfServiceController(
        ITechnicianCheckInService checkInService,
        IValidator<CheckInRequest> checkInValidator,
        IValidator<CheckOutRequest> checkOutValidator,
        IValidator<StartSelfMaintenanceRequest> startMaintenanceValidator,
        IAssetService assetService,
        IMaintenanceOrderService maintenanceOrderService,
        IMaintenanceScheduleService maintenanceScheduleService,
        IServiceTicketService serviceTicketService,
        IEvidenceService evidenceService,
        ITechnicianHomeService homeService,
        IValidator<ScheduleMaintenanceOrderRequest> scheduleValidator)
    {
        _scheduleValidator = scheduleValidator;
        _homeService = homeService;
        _evidenceService = evidenceService;
        _checkInService = checkInService;
        _checkInValidator = checkInValidator;
        _checkOutValidator = checkOutValidator;
        _startMaintenanceValidator = startMaintenanceValidator;
        _assetService = assetService;
        _maintenanceOrderService = maintenanceOrderService;
        _maintenanceScheduleService = maintenanceScheduleService;
        _serviceTicketService = serviceTicketService;
    }

    // Resumen del Inicio: estado, visita en curso, agenda ordenada y stock bajo de su zona.
    [HttpGet("home")]
    public async Task<ActionResult<TechnicianHomeDto>> GetHome(CancellationToken cancellationToken)
    {
        return Ok(await _homeService.GetAsync(CurrentTechnicianId, cancellationToken));
    }

    [HttpGet("status")]
    public async Task<ActionResult<TechnicianSelfStatusDto>> GetStatus(CancellationToken cancellationToken)
    {
        return Ok(await _checkInService.GetMyStatusAsync(CurrentTechnicianId, cancellationToken));
    }

    // Lista abierta entre los técnicos que cubren la ciudad del activo — no solo las propias.
    [HttpGet("pending-installations")]
    public async Task<ActionResult<PagedResult<PendingInstallationDto>>> GetPendingInstallations([FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _checkInService.ListPendingInstallationsAsync(CurrentTechnicianId, page, pageSize, cancellationToken));
    }

    // Solo lectura: órdenes de mantenimiento asignadas a otros técnicos, en ciudades que este técnico
    // cubre. No habilita check-in — el motor de asignación sigue eligiendo un único técnico por orden.
    [HttpGet("coverage-maintenance-orders")]
    public async Task<ActionResult<PagedResult<MaintenanceOrderDto>>> GetCoverageMaintenanceOrders([FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _maintenanceOrderService.ListInCoverageAsync(CurrentTechnicianId, page, pageSize, cancellationToken));
    }

    // Tickets pendientes de las máquinas vinculadas al técnico que atiende otro (o nadie): solo lectura.
    [HttpGet("machine-tickets")]
    public async Task<ActionResult<PagedResult<ServiceTicketDto>>> GetMachineTickets([FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _serviceTicketService.ListForLinkedMachinesAsync(CurrentTechnicianId, page, pageSize, cancellationToken));
    }

    // Cronogramas de activos en ciudades cubiertas por el técnico — misma info que ve Staff en el
    // módulo de Cronogramas.
    [HttpGet("coverage-schedules")]
    public async Task<ActionResult<PagedResult<MaintenanceScheduleDto>>> GetCoverageSchedules([FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _maintenanceScheduleService.ListInCoverageAsync(CurrentTechnicianId, page, pageSize, cancellationToken));
    }

    // Igual que coverage-maintenance-orders pero para tickets: tickets activos de otros técnicos en
    // ciudades cubiertas. Los que aún no arrancó nadie se pueden tomar vía POST tickets/{id}/claim.
    [HttpGet("coverage-tickets")]
    public async Task<ActionResult<PagedResult<ServiceTicketDto>>> GetCoverageTickets([FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _serviceTicketService.ListInCoverageAsync(CurrentTechnicianId, page, pageSize, cancellationToken));
    }

    // Autoasignación: toma una orden libre o asignada a otro técnico que aún no la inició.
    [HttpPost("maintenance-orders/{id:guid}/claim")]
    public async Task<ActionResult<MaintenanceOrderDto>> ClaimMaintenanceOrder(Guid id, CancellationToken cancellationToken)
    {
        return Ok(await _maintenanceOrderService.ClaimAsync(id, CurrentTechnicianId, cancellationToken));
    }

    // Fija o cambia cuándo planea hacer el mantenimiento. El cliente lo ve y puede pedir un cambio en el hilo de comentarios.
    [HttpPost("maintenance-orders/{id:guid}/schedule")]
    public async Task<ActionResult<MaintenanceOrderDto>> ScheduleMaintenanceOrder(Guid id, [FromBody] ScheduleMaintenanceOrderRequest request, CancellationToken cancellationToken)
    {
        await _scheduleValidator.ValidateAndThrowAsync(request, cancellationToken);

        var userId = Guid.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)!);
        return Ok(await _maintenanceOrderService.ScheduleAsync(id, CurrentTechnicianId, userId, request.PlannedAt, cancellationToken));
    }

    // Mantenimiento a demanda iniciado por el propio técnico: el body es el del staff (POST /maintenance-orders) más un
    // plannedAt opcional, y la orden nace asignada a él. Sin plannedAt lo empieza ahora; con él queda programado y el
    // cliente ve la fecha. Después sigue el check-in normal.
    [HttpPost("maintenance-orders")]
    public async Task<ActionResult<MaintenanceOrderDto>> StartMaintenance([FromBody] StartSelfMaintenanceRequest request, CancellationToken cancellationToken)
    {
        await _startMaintenanceValidator.ValidateAndThrowAsync(request, cancellationToken);

        var order = await _checkInService.StartMaintenanceAsync(CurrentTechnicianId, request, cancellationToken);
        return CreatedAtAction(nameof(MaintenanceOrdersController.GetById), "MaintenanceOrders", new { id = order.Id }, order);
    }

    // Se arrepiente de un mantenimiento que inició él mismo y todavía no empezó (sin check-in).
    [HttpPost("maintenance-orders/{id:guid}/cancel")]
    public async Task<ActionResult<MaintenanceOrderDto>> CancelSelfStartedMaintenance(Guid id, CancellationToken cancellationToken)
    {
        return Ok(await _maintenanceOrderService.CancelSelfStartedAsync(id, CurrentTechnicianId, cancellationToken));
    }

    // Autoasignación: toma un ticket libre o asignado a otro técnico que aún no lo inició.
    [HttpPost("tickets/{id:guid}/claim")]
    public async Task<ActionResult<ServiceTicketDto>> ClaimTicket(Guid id, CancellationToken cancellationToken)
    {
        return Ok(await _serviceTicketService.ClaimAsync(id, CurrentTechnicianId, cancellationToken));
    }

    // Evidencia (antes / después / contador / firma del cliente). Se sube ANTES del check-in/out y su id viaja en esa petición.
    // multipart/form-data: file + kind (Antes|Despues|Contador|Firma) + exactamente uno de ticketId / orderId / assetId
    // (assetId solo para la firma de una instalación). La firma exige además signerName y signerRole (quién firma y su cargo).
    [HttpPost("evidence")]
    [NoRequestScopedDbConnection] // no retener una conexión del pool mientras sube la foto (AUDIT.md H-14)
    [RequestSizeLimit(12 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 12 * 1024 * 1024)]
    public async Task<ActionResult<EvidenceDto>> UploadEvidence(
        IFormFile file, [FromForm] string kind, [FromForm] Guid? ticketId, [FromForm] Guid? orderId, [FromForm] Guid? assetId,
        [FromForm] string? signerName, [FromForm] string? signerRole, CancellationToken cancellationToken)
    {
        if (!Enum.TryParse<EvidenceKind>(kind, out var parsedKind) || !Enum.IsDefined(parsedKind))
        {
            throw new ValidationException($"kind debe ser uno de: {string.Join(", ", Enum.GetNames<EvidenceKind>())}.");
        }

        await using var stream = file.OpenReadStream();
        return Ok(await _evidenceService.UploadAsync(
            CurrentTechnicianId, parsedKind, ticketId, orderId, assetId, stream, signerName, signerRole, cancellationToken));
    }

    [HttpPost("check-in")]
    public async Task<ActionResult<TechnicianSelfStatusDto>> CheckIn([FromBody] CheckInRequest request, CancellationToken cancellationToken)
    {
        await _checkInValidator.ValidateAndThrowAsync(request, cancellationToken);

        return Ok(await _checkInService.CheckInAsync(CurrentTechnicianId, request, cancellationToken));
    }

    [HttpPost("check-out")]
    public async Task<ActionResult<TechnicianSelfStatusDto>> CheckOut([FromBody] CheckOutRequest request, CancellationToken cancellationToken)
    {
        await _checkOutValidator.ValidateAndThrowAsync(request, cancellationToken);

        return Ok(await _checkInService.CheckOutAsync(CurrentTechnicianId, request, cancellationToken));
    }

    private Guid CurrentTechnicianId =>
        Guid.TryParse(User.FindFirstValue("technician_id"), out var id)
            ? id
            : throw new ForbiddenException("Tu usuario no tiene un perfil de técnico asociado.");
}
