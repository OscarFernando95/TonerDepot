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

// Inicio de una visita.
public partial class TechnicianCheckInService
{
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
}
