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

// Cierre de una visita: validaciones, evidencias, piezas y contador.
public partial class TechnicianCheckInService
{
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

    // Lo que se sabe de la visita abierta antes de validar nada.
    private sealed record OpenVisit(
        Technician Technician, TimeLog Log, ServiceTicket? Ticket, Guid? TicketAssetId, Guid? OpenOrderAssetId,
        Guid? AssetForCounterCheck, bool IsInstallationCheckout, bool IsOrderCheckout)
    {
        public bool IsVisitCheckout => Log.ServiceTicketId.HasValue || Log.MaintenanceOrderId.HasValue;
        public bool IsRevisit => Ticket?.ReopenedAt != null;
    }

    private sealed record VisitEvidence(Evidence? After, Evidence? Counter, Evidence? Signature);

    // Se valida todo antes de mutar nada, para no dejar el check-out cerrado con datos a medias.
    private async Task CloseVisitAsync(Guid technicianId, CheckOutRequest request, Action<Guid> onClosingLog, CancellationToken cancellationToken)
    {
        var visit = await LoadOpenVisitAsync(technicianId, onClosingLog, request.Resolved, cancellationToken);

        await EnsureRequiredFieldsAsync(visit, request, cancellationToken);
        var revisitNeedsCounter = await EnsureRevisitCounterAsync(visit, request, cancellationToken);
        await EnsureRequiredPartsAsync(visit, request, cancellationToken);
        await EnsureCounterReadingAsync(visit, request, cancellationToken);
        var evidence = await RequireClosingEvidenceAsync(visit, request, revisitNeedsCounter, cancellationToken);

        await ConsumePartsAsync(visit, request, cancellationToken);
        await CloseTimeLogAsync(visit, request, evidence, cancellationToken);
        if (visit.IsInstallationCheckout)
        {
            await ApplyInstallationAsync(visit, request, cancellationToken);
        }
        var orderFromReading = await RegisterVisitReadingAsync(visit, request, cancellationToken);
        RegisterExternalAsset(visit.Ticket, request);
        if (orderFromReading is not null)
        {
            await _assignmentEngine.AssignMaintenanceOrderAsync(orderFromReading, cancellationToken);
        }
        await ResolveWorkAsync(visit, request, cancellationToken);

        // ÚNICO punto de persistencia de todo el check-out: cierre del TimeLog, técnico a Disponible,
        // lectura de contador, cronograma, asignación de la orden generada y el cierre del
        // ticket/orden. Antes eran hasta tres commits sucesivos; si el último fallaba, la visita
        // quedaba cerrada y el técnico Disponible pero el ticket seguía EnProceso — y el reintento
        // natural (volver a hacer check-in, que EnProceso permite) grababa una MeterReading
        // DUPLICADA, que corrompe tanto los umbrales de mantenimiento como el promedio de impresiones
        // por mes del contrato (CODE_QUALITY_AUDIT.md hallazgo #8).
        await _db.SaveChangesAsync(cancellationToken);
    }

    private async Task<OpenVisit> LoadOpenVisitAsync(Guid technicianId, Action<Guid> onClosingLog, bool resolved, CancellationToken cancellationToken)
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

        var isInstallationCheckout = openLog.AssetId.HasValue && resolved;
        var isOrderCheckout = openLog.MaintenanceOrderId.HasValue && resolved;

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

        return new OpenVisit(technician, openLog, openTicket, ticketAssetId, openOrderAssetId, assetForCounterCheck, isInstallationCheckout, isOrderCheckout);
    }

    // Datos obligatorios según el tipo de cierre.
    private async Task EnsureRequiredFieldsAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var isInstallationCheckout = visit.IsInstallationCheckout;
        var isOrderCheckout = visit.IsOrderCheckout;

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
    }

    // Devuelve si el cierre exige contador por ser la visita de un ticket reabierto.
    private async Task<bool> EnsureRevisitCounterAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var ticketAssetId = visit.TicketAssetId;

        // Visita de un ticket reabierto: no repite fotos ni firma; la prueba es el contador y su foto. Los equipos sin
        // contador (cómputo) y los no catalogados no tienen lectura que pedir.
        var revisitNeedsCounter = visit.IsRevisit && request.Resolved && ticketAssetId.HasValue
            && await _db.Assets.AnyAsync(a => a.Id == ticketAssetId.Value && a.Type == AssetType.Impresora, cancellationToken);
        if (revisitNeedsCounter && !request.InitialCounterValue.HasValue)
        {
            throw InvalidInput(nameof(CheckOutRequest.InitialCounterValue), "Debes ingresar el contador para cerrar un ticket reabierto.");
        }

        return revisitNeedsCounter;
    }

    private async Task EnsureRequiredPartsAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var openTicket = visit.Ticket;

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
    }

    // La lectura no puede retroceder ni quedar fuera de la vigencia del contrato.
    private async Task EnsureCounterReadingAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var assetForCounterCheck = visit.AssetForCounterCheck;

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
    }

    private async Task<VisitEvidence> RequireClosingEvidenceAsync(OpenVisit visit, CheckOutRequest request, bool revisitNeedsCounter, CancellationToken cancellationToken)
    {
        var (technician, openLog, ticketAssetId) = (visit.Technician, visit.Log, visit.TicketAssetId);
        var (isInstallationCheckout, isOrderCheckout) = (visit.IsInstallationCheckout, visit.IsOrderCheckout);
        var (isVisitCheckout, isRevisit) = (visit.IsVisitCheckout, visit.IsRevisit);

        // Foto "después": obligatoria al resolver un ticket u orden. Se valida antes de mutar nada.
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

        return new VisitEvidence(afterPhoto, counterPhoto, signature);
    }

    private async Task ConsumePartsAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var (technician, openLog, openTicket, isVisitCheckout) = (visit.Technician, visit.Log, visit.Ticket, visit.IsVisitCheckout);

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
    }

    // Cierra el registro de tiempo (con ubicación y evidencias) y deja libre al técnico.
    private async Task CloseTimeLogAsync(OpenVisit visit, CheckOutRequest request, VisitEvidence evidence, CancellationToken cancellationToken)
    {
        var (technician, openLog) = (visit.Technician, visit.Log);
        var technicianId = technician.Id;
        var (afterPhoto, counterPhoto, signature) = evidence;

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
    }

    private async Task ApplyInstallationAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var (technician, openLog) = (visit.Technician, visit.Log);
        var technicianId = technician.Id;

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

    // Lectura de una visita de ticket u orden; puede generar una orden de mantenimiento.
    private async Task<MaintenanceOrder?> RegisterVisitReadingAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var (technician, ticketAssetId, openOrderAssetId) = (visit.Technician, visit.TicketAssetId, visit.OpenOrderAssetId);
        var isInstallationCheckout = visit.IsInstallationCheckout;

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

        return orderFromTicketReading;
    }

    private static void RegisterExternalAsset(ServiceTicket? openTicket, CheckOutRequest request)
    {
        // Totalmente opcional y solo aplica a tickets sin Asset (cliente sin contrato) — no se exige
        // ningún dato, el técnico deja constancia de lo que alcanzó a identificar del equipo.
        if (openTicket is not null && openTicket.AssetId is null)
        {
            if (request.ExternalAssetBrand is not null) openTicket.ExternalAssetBrand = request.ExternalAssetBrand.Trim();
            if (request.ExternalAssetModel is not null) openTicket.ExternalAssetModel = request.ExternalAssetModel.Trim();
            if (request.ExternalAssetCounter is not null) openTicket.ExternalAssetCounter = request.ExternalAssetCounter;
        }
    }

    private async Task ResolveWorkAsync(OpenVisit visit, CheckOutRequest request, CancellationToken cancellationToken)
    {
        var (technician, openLog) = (visit.Technician, visit.Log);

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
    }
}
