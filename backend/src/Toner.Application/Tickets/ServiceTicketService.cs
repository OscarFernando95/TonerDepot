using Microsoft.EntityFrameworkCore;
using Toner.Application.Common.Paging;
using Toner.Application.Assignment;
using Toner.Application.Common;
using Toner.Application.Common.Dtos;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Interfaces;
using Toner.Application.Tickets.Dtos;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

using Toner.Application.Assets;

namespace Toner.Application.Tickets;

public class ServiceTicketService : IServiceTicketService
{
    // Asignado solo se alcanza vía AssignAsync (que además crea el AssignmentHistory), nunca por SetStatusAsync.
    private static readonly Dictionary<ServiceTicketStatus, ServiceTicketStatus[]> AllowedTransitions = new()
    {
        [ServiceTicketStatus.Abierto] = new[] { ServiceTicketStatus.Cancelado },
        [ServiceTicketStatus.SinAsignar] = new[] { ServiceTicketStatus.Cancelado },
        [ServiceTicketStatus.Asignado] = new[] { ServiceTicketStatus.EnProceso, ServiceTicketStatus.Cancelado },
        [ServiceTicketStatus.EnProceso] = new[] { ServiceTicketStatus.Resuelto, ServiceTicketStatus.Cancelado },
        [ServiceTicketStatus.Resuelto] = new[] { ServiceTicketStatus.Cerrado, ServiceTicketStatus.EnProceso },
        [ServiceTicketStatus.Cerrado] = Array.Empty<ServiceTicketStatus>(),
        [ServiceTicketStatus.Cancelado] = Array.Empty<ServiceTicketStatus>()
    };

    // Antes de EnProceso todavía se puede reasignar a otro técnico sin restricción especial.
    private static readonly ServiceTicketStatus[] AssignableStatuses =
    {
        ServiceTicketStatus.Abierto, ServiceTicketStatus.SinAsignar, ServiceTicketStatus.Asignado
    };

    private readonly IApplicationDbContext _db;
    private readonly IAssignmentEngine _assignmentEngine;
    private readonly Toner.Application.Inventory.IInventoryConsumptionService? _inventory;

    // inventory es opcional solo para los tests que no ejercitan el stock; en la API siempre se inyecta.
    public ServiceTicketService(IApplicationDbContext db, IAssignmentEngine assignmentEngine, Toner.Application.Inventory.IInventoryConsumptionService? inventory = null)
    {
        _db = db;
        _assignmentEngine = assignmentEngine;
        _inventory = inventory;
    }

    public async Task<ServiceTicketDto> CreateAsync(RequestingUser requestingUser, CreateServiceTicketRequest request, CancellationToken cancellationToken = default)
    {
        // La validación del payload va ANTES de tocar la base: es más barata, y sobre todo un
        // Priority inválido tiene que salir como ValidationException → 400 (CODE_QUALITY_AUDIT.md
        // hallazgo #20). Si la consulta de la sede corriera primero, una petición con Priority
        // inválido devolvería el error de esa consulta y no el de validación.
        var priority = string.IsNullOrEmpty(request.Priority)
            ? ServiceTicketPriority.Media
            : EnumParsing.ParseOrThrow<ServiceTicketPriority>(request.Priority, nameof(request.Priority));

        // La consulta ahora es incondicional (antes solo corría para no-staff): su resultado también
        // alimenta ServiceTicket.ClientId, la columna denormalizada que usa la política RLS. Sigue
        // siendo una sola consulta, que sirve para el chequeo de autorización y para la captura.
        var locationClientId = await _db.ClientLocations
            .Where(l => l.Id == request.ClientLocationId)
            .Select(l => l.ClientId)
            .FirstAsync(cancellationToken);

        if (!requestingUser.IsStaff && locationClientId != requestingUser.RequireClientId())
        {
            throw new ForbiddenException("No puedes reportar tickets para una sede que no pertenece a tu cliente.");
        }

        // Un cliente con acceso a ciertas sedes solo reporta en ellas.
        var allowedLocations = await _db.AllowedLocationIdsAsync(requestingUser, cancellationToken);
        if (allowedLocations is not null && !allowedLocations.Contains(request.ClientLocationId))
        {
            throw new ForbiddenException("No tienes acceso a esa sede.");
        }

        var ticket = new ServiceTicket
        {
            ClientLocationId = request.ClientLocationId,
            // Captura al escribir: el ticket queda atado al cliente dueño de la sede en este momento
            // (ver ServiceTicket.ClientId). ClientLocation.ClientId es inmutable, así que no puede
            // desincronizarse después.
            ClientId = locationClientId,
            AssetId = request.AssetId,
            ReportedByUserId = requestingUser.UserId,
            Description = request.Description.Trim(),
            Status = ServiceTicketStatus.Abierto,
            Priority = priority
        };

        _db.ServiceTickets.Add(ticket);

        if (request.RequiredParts.Count > 0)
        {
            if (!requestingUser.IsStaff)
            {
                throw new ForbiddenException("Solo el personal puede definir las piezas obligatorias de un ticket.");
            }
            await ReplaceRequiredPartsAsync(ticket, request.RequiredParts, cancellationToken);
        }

        // Intento de asignación automática por cobertura/carga apenas se crea el ticket; si no hay
        // candidato, el motor mismo deja el ticket en SinAsignar y registra el intento fallido.
        // Corre ANTES del SaveChanges y sobre la entidad todavía sin guardar: el ticket y su
        // asignación (o su AssignmentHistory de intento fallido) se persisten en un único commit.
        // Antes eran dos, y si el segundo fallaba el ticket quedaba en Abierto sin que nada volviera
        // a intentar asignarlo (CODE_QUALITY_AUDIT.md hallazgo #8).
        await _assignmentEngine.AssignServiceTicketAsync(ticket, cancellationToken);

        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(ticket.Id, cancellationToken);
    }

    public async Task<PagedResult<ServiceTicketDto>> ListAsync(
        RequestingUser requestingUser, int? page, int? pageSize, ServiceTicketListFilter? filter = null, CancellationToken cancellationToken = default)
    {
        // Sobre la ENTIDAD, antes de proyectar: el DTO expone Status/Priority como texto (ToString) y EF no puede
        // traducir comparaciones sobre eso.
        var query = _db.ServiceTickets.AsQueryable();

        if (requestingUser.IsTechnician)
        {
            query = query.Where(t => t.TechnicianId == requestingUser.TechnicianId);
        }
        else if (!requestingUser.IsStaff)
        {
            var clientId = requestingUser.RequireClientId();
            query = query.Where(t => t.ClientId == clientId);

            var allowedLocations = await _db.AllowedLocationIdsAsync(requestingUser, cancellationToken);
            if (allowedLocations is not null)
            {
                query = query.Where(t => allowedLocations.Contains(t.ClientLocationId));
            }
        }

        // Filtros del servidor (AUDIT.md H-11): van DESPUÉS del aislamiento del rol, así que son un AND y un clientId
        // ajeno nunca amplía lo que ve un Cliente o un Técnico.
        if (filter is not null)
        {
            if (!string.IsNullOrWhiteSpace(filter.Status))
            {
                var status = EnumParsing.ParseOrThrow<ServiceTicketStatus>(filter.Status, nameof(filter.Status));
                query = query.Where(t => t.Status == status);
            }

            if (!string.IsNullOrWhiteSpace(filter.Priority))
            {
                var priority = EnumParsing.ParseOrThrow<ServiceTicketPriority>(filter.Priority, nameof(filter.Priority));
                query = query.Where(t => t.Priority == priority);
            }

            if (filter.ClientId is { } clientIdFilter)
            {
                query = query.Where(t => t.ClientId == clientIdFilter);
            }

            if (!string.IsNullOrWhiteSpace(filter.Search))
            {
                var term = filter.Search.Trim().ToLower();
                query = query.Where(t =>
                    t.Description.ToLower().Contains(term)
                    || t.ClientLocation.Name.ToLower().Contains(term)
                    || t.ClientLocation.Client.Name.ToLower().Contains(term)
                    || (t.Asset != null && t.Asset.SerialNumber.ToLower().Contains(term)));
            }
        }

        // Desempate por Id: sin él, paginar por offset con CreatedAt repetido puede repetir o saltarse filas.
        var result = await ProjectedFrom(query.OrderByDescending(t => t.CreatedAt).ThenByDescending(t => t.Id))
            .ToOffsetPageAsync(page, pageSize, cancellationToken);

        if (requestingUser.IsClient)
        {
            foreach (var item in result.Items)
            {
                HideInternalData(item);
            }
        }
        else
        {
            await AttachAttendingTechniciansAsync(result.Items, cancellationToken);
        }

        return result;
    }

    private static void HideInternalData(ServiceTicketDto ticket)
    {
        ticket.AssetUnderContract = false;
        ticket.ReopenReason = null;
        ticket.ReopenedAt = null;
        ticket.RequiredParts = new();
    }

    // Atención en curso = visita abierta (check-in sin check-out) sobre el ticket.
    private async Task AttachAttendingTechniciansAsync(IReadOnlyList<ServiceTicketDto> items, CancellationToken cancellationToken)
    {
        if (items.Count == 0)
        {
            return;
        }

        var ids = items.Select(i => i.Id).ToList();
        var open = await _db.TimeLogs
            .Where(t => t.EndTime == null && t.ServiceTicketId != null && ids.Contains(t.ServiceTicketId.Value))
            .Select(t => new { TicketId = t.ServiceTicketId!.Value, t.Technician.User.FullName })
            .ToListAsync(cancellationToken);

        foreach (var item in items)
        {
            var names = open.Where(o => o.TicketId == item.Id).Select(o => AssetService.ShortName(o.FullName)).Order().ToList();
            item.AttendingTechnicianName = names.Count == 0 ? null : string.Join(", ", names);
        }
    }

    public async Task<PagedResult<ServiceTicketDto>> ListForLinkedMachinesAsync(Guid technicianId, int? page, int? pageSize, CancellationToken cancellationToken = default)
    {
        var activeStatuses = new[]
        {
            ServiceTicketStatus.Abierto, ServiceTicketStatus.SinAsignar, ServiceTicketStatus.Asignado, ServiceTicketStatus.EnProceso
        };

        var linkedAssets = _db.TechnicianAssets.Where(ta => ta.TechnicianId == technicianId).Select(ta => ta.AssetId);

        var query = _db.ServiceTickets.Where(t =>
            activeStatuses.Contains(t.Status) &&
            t.TechnicianId != technicianId &&
            t.AssetId != null &&
            linkedAssets.Contains(t.AssetId.Value));

        return await ProjectedFrom(query)
            .OrderByDescending(t => t.CreatedAt)
            .ToOffsetPageAsync(page, pageSize, cancellationToken);
    }

    public async Task<PagedResult<ServiceTicketDto>> ListInCoverageAsync(Guid technicianId, int? page, int? pageSize, CancellationToken cancellationToken = default)
    {
        var coveredCityIds = await _db.CoveredCityIds(technicianId).ToListAsync(cancellationToken);

        if (coveredCityIds.Count == 0)
        {
            return PagedResultFactory.Empty<ServiceTicketDto>(pageSize);
        }

        var activeStatuses = new[]
        {
            ServiceTicketStatus.Abierto, ServiceTicketStatus.SinAsignar, ServiceTicketStatus.Asignado, ServiceTicketStatus.EnProceso
        };

        var query = _db.ServiceTickets.Where(t =>
            activeStatuses.Contains(t.Status) &&
            t.TechnicianId != technicianId &&
            coveredCityIds.Contains(t.ClientLocation.CityId));

        return await ProjectedFrom(query).OrderByDescending(t => t.CreatedAt).ToOffsetPageAsync(page, pageSize, cancellationToken);
    }

    public async Task<ServiceTicketDto> GetByIdAsync(RequestingUser requestingUser, Guid id, CancellationToken cancellationToken = default)
    {
        var ticket = await Projected(_db).FirstOrDefaultAsync(t => t.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(ServiceTicket), id);

        if (requestingUser.IsTechnician && ticket.TechnicianId != requestingUser.TechnicianId)
        {
            throw new ForbiddenException("Este ticket no está asignado a ti.");
        }

        if (!requestingUser.IsStaff && !requestingUser.IsTechnician && ticket.ClientId != requestingUser.RequireClientId())
        {
            throw new ForbiddenException("No puedes ver un ticket que no pertenece a tu cliente.");
        }

        var allowedLocations = await _db.AllowedLocationIdsAsync(requestingUser, cancellationToken);
        if (allowedLocations is not null && !allowedLocations.Contains(ticket.ClientLocationId))
        {
            throw new ForbiddenException("No tienes acceso a la sede de este ticket.");
        }

        // El cliente no ve contratos, indicaciones de reapertura ni piezas obligatorias.
        if (requestingUser.IsClient)
        {
            HideInternalData(ticket);
        }

        // Notas internas del técnico: solo para staff y el técnico asignado, nunca para el cliente. Se
        // resuelven aquí y no en la proyección compartida para no cargar una subconsulta en cada listado.
        if (ticket.ResolvedAt != null && (requestingUser.IsStaff || requestingUser.IsTechnician))
        {
            var closedLogs = await _db.TimeLogs
                .Where(l => l.ServiceTicketId == id && l.EndTime != null)
                .OrderBy(l => l.EndTime)
                .Select(l => new { l.StartTime, l.EndTime, l.Notes })
                .ToListAsync(cancellationToken);

            if (closedLogs.Count > 0)
            {
                // Suma de todas las visitas cerradas: un ticket con pausas tiene más de un TimeLog.
                ticket.ResolutionDurationMinutes = (int)Math.Round(
                    closedLogs.Sum(l => (l.EndTime!.Value - l.StartTime).TotalMinutes));
                ticket.ResolutionNotes = closedLogs
                    .Select(l => l.Notes)
                    .LastOrDefault(n => !string.IsNullOrWhiteSpace(n));
            }
        }

        if (requestingUser.IsStaff)
        {
            ticket.ConsumedParts = await ConsumedPartsAsync(id, cancellationToken);
        }

        return ticket;
    }

    private Task<List<TicketConsumedPartDto>> ConsumedPartsAsync(Guid ticketId, CancellationToken cancellationToken) =>
        _db.InventoryMovements
            .Where(m => m.ServiceTicketId == ticketId && m.Type == InventoryMovementType.Consumo)
            .OrderBy(m => m.OccurredAt)
            .ThenBy(m => m.InventoryItem.Name)
            .Select(m => new TicketConsumedPartDto
            {
                ItemName = m.InventoryItem.Name,
                // El consumo resta del inventario (Delta negativo); aquí se muestra cuánto se usó.
                Quantity = -m.Delta,
                Unit = m.InventoryItem.Unit,
                SourceName = m.InventoryLocation.Zone != null ? m.InventoryLocation.Zone.Name : m.InventoryLocation.Name ?? "Bodega principal",
                RegisteredByName = _db.Users.Where(u => u.Id == m.CreatedByUserId).Select(u => u.FullName).FirstOrDefault(),
                DeliveredToUser = m.DeliveredToUser,
                OccurredAt = m.OccurredAt
            })
            .ToListAsync(cancellationToken);

    public async Task<ServiceTicketDto> AssignAsync(Guid id, AssignTicketRequest request, Guid assignedByUserId, CancellationToken cancellationToken = default)
    {
        var ticket = await _db.ServiceTickets.FirstOrDefaultAsync(t => t.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(ServiceTicket), id);

        if (!AssignableStatuses.Contains(ticket.Status))
        {
            throw new ConflictException($"No se puede asignar un ticket en estado '{ticket.Status}'.");
        }

        ticket.TechnicianId = request.TechnicianId;
        ticket.Status = ServiceTicketStatus.Asignado;

        _db.AssignmentHistories.Add(new AssignmentHistory
        {
            ServiceTicketId = ticket.Id,
            ClientId = ticket.ClientId,
            TechnicianId = request.TechnicianId,
            AssignedByUserId = assignedByUserId,
            AssignmentType = AssignmentType.Manual,
            Reason = request.Reason?.Trim()
        });

        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(id, cancellationToken);
    }

    public async Task<ServiceTicketDto> ClaimAsync(Guid id, Guid technicianId, CancellationToken cancellationToken = default)
    {
        var ticket = await _db.ServiceTickets.FirstOrDefaultAsync(t => t.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(ServiceTicket), id);

        if (!AssignableStatuses.Contains(ticket.Status))
        {
            throw new ConflictException($"No se puede tomar un ticket en estado '{ticket.Status}'.");
        }

        if (ticket.TechnicianId == technicianId)
        {
            throw new ConflictException("Este ticket ya está asignado a ti.");
        }

        var claimingUserId = await _db.Technicians
            .Where(t => t.Id == technicianId)
            .Select(t => t.UserId)
            .FirstAsync(cancellationToken);

        ticket.TechnicianId = technicianId;
        ticket.Status = ServiceTicketStatus.Asignado;

        _db.AssignmentHistories.Add(new AssignmentHistory
        {
            ServiceTicketId = ticket.Id,
            ClientId = ticket.ClientId,
            TechnicianId = technicianId,
            AssignedByUserId = claimingUserId,
            AssignmentType = AssignmentType.Reclamada
        });

        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(id, cancellationToken);
    }

    public async Task<ServiceTicketDto> SetStatusAsync(Guid id, string status, CancellationToken cancellationToken = default, string? reason = null)
    {
        var current = await _db.ServiceTickets.FirstOrDefaultAsync(t => t.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(ServiceTicket), id);
        var reopening = current.Status == ServiceTicketStatus.Resuelto && status == nameof(ServiceTicketStatus.EnProceso);
        if (reopening && string.IsNullOrWhiteSpace(reason))
        {
            throw new FluentValidation.ValidationException(new[] { new FluentValidation.Results.ValidationFailure("Reason",
                "Escribe el motivo de la reapertura para que el técnico sepa qué faltó.") });
        }

        var ticket = await PrepareStatusChangeAsync(id, status, cancellationToken);
        if (reopening)
        {
            ticket.ReopenReason = reason!.Trim();
            ticket.ReopenedAt = DateTime.UtcNow;
        }
        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(id, cancellationToken);
    }

    // Igual que SetStatusAsync pero sin guardar — ver IServiceTicketService.
    public async Task<ServiceTicket> PrepareStatusChangeAsync(Guid id, string status, CancellationToken cancellationToken = default)
    {
        var ticket = await _db.ServiceTickets.FirstOrDefaultAsync(t => t.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(ServiceTicket), id);

        var newStatus = EnumParsing.ParseOrThrow<ServiceTicketStatus>(status, "Status");

        if (!AllowedTransitions[ticket.Status].Contains(newStatus))
        {
            throw new ConflictException($"No se puede pasar de '{ticket.Status}' a '{newStatus}'.");
        }

        ticket.Status = newStatus;
        ticket.ResolvedAt = newStatus == ServiceTicketStatus.Resuelto ? DateTime.UtcNow : ticket.ResolvedAt;
        ticket.ClosedAt = newStatus == ServiceTicketStatus.Cerrado ? DateTime.UtcNow : ticket.ClosedAt;

        return ticket;
    }

    public async Task<PagedResult<AssignmentHistoryDto>> GetAssignmentHistoryAsync(Guid id, string? cursor, int? pageSize, CancellationToken cancellationToken = default)
    {
        var ticketExists = await _db.ServiceTickets.AnyAsync(t => t.Id == id, cancellationToken);
        if (!ticketExists)
        {
            throw new NotFoundException(nameof(ServiceTicket), id);
        }

        var query = _db.AssignmentHistories.Where(a => a.ServiceTicketId == id);

        var position = PageCursor.Decode(cursor);
        if (position is not null)
        {
            var (ts, lastId) = position.Value;
            query = query.Where(a => a.AssignedAt < ts || (a.AssignedAt == ts && a.Id.CompareTo(lastId) < 0));
        }

        return await query
            .OrderByDescending(a => a.AssignedAt).ThenByDescending(a => a.Id)
            .Select(a => new AssignmentHistoryDto
            {
                Id = a.Id,
                TechnicianId = a.TechnicianId,
                TechnicianName = a.Technician != null ? a.Technician.User.FullName : null,
                AssignedByUserName = a.AssignedByUser != null ? a.AssignedByUser.FullName : null,
                AssignmentType = a.AssignmentType.ToString(),
                Reason = a.Reason,
                AssignedAt = a.AssignedAt
            })
            .ToCursorPageAsync(pageSize, last => PageCursor.Encode(last.AssignedAt, last.Id), cancellationToken);
    }

    // Reemplaza el conjunto de piezas obligatorias del ticket (solo personal). Mientras el ticket siga abierto.
    public async Task<ServiceTicketDto> SetRequiredPartsAsync(Guid id, SetRequiredPartsRequest request, CancellationToken cancellationToken = default)
    {
        var ticket = await _db.ServiceTickets.Include(t => t.RequiredParts).FirstOrDefaultAsync(t => t.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(ServiceTicket), id);

        if (ticket.Status is ServiceTicketStatus.Resuelto or ServiceTicketStatus.Cerrado or ServiceTicketStatus.Cancelado)
        {
            throw new ConflictException("El ticket ya está terminado: no se pueden cambiar sus piezas obligatorias.");
        }

        await ReplaceRequiredPartsAsync(ticket, request.Parts, cancellationToken);
        ticket.UpdatedAt = DateTime.UtcNow; // marca el ticket como modificado para que se avise en tiempo real
        await _db.SaveChangesAsync(cancellationToken);
        return await ToDtoAsync(ticket.Id, cancellationToken);
    }

    private async Task ReplaceRequiredPartsAsync(ServiceTicket ticket, IReadOnlyCollection<RequiredPartInput> parts, CancellationToken cancellationToken)
    {
        if (parts.Any(p => p.Quantity < 1 || p.Quantity > 1000))
        {
            throw new FluentValidation.ValidationException(new[] { new FluentValidation.Results.ValidationFailure("RequiredParts", "La cantidad de cada pieza debe estar entre 1 y 1000.") });
        }

        if (parts.GroupBy(p => p.ItemId).Any(g => g.Count() > 1))
        {
            throw new FluentValidation.ValidationException(new[] { new FluentValidation.Results.ValidationFailure("RequiredParts", "No puedes repetir una pieza obligatoria: ajusta su cantidad en vez de agregarla dos veces.") });
        }

        var wanted = parts.ToDictionary(p => p.ItemId, p => p.Quantity);
        var ids = wanted.Keys.ToList();
        var found = await _db.InventoryItems.Where(i => ids.Contains(i.Id)).Select(i => i.Id).ToListAsync(cancellationToken);
        if (found.Count != ids.Count)
        {
            throw new FluentValidation.ValidationException(new[] { new FluentValidation.Results.ValidationFailure("RequiredParts", "Alguna de las piezas indicadas no existe.") });
        }

        var current = ticket.RequiredParts.ToList();

        // Solo se puede exigir lo que hay en la zona del equipo: se revisa lo nuevo o lo que sube de cantidad.
        if (_inventory is not null)
        {
            var increased = wanted.Where(w => w.Value > (current.FirstOrDefault(c => c.InventoryItemId == w.Key)?.Quantity ?? 0)).ToList();
            if (increased.Count > 0)
            {
                var stock = await _inventory.GetStockAsync(ticket.AssetId, ticket.ClientLocationId, increased.Select(i => i.Key).ToList(), cancellationToken);
                var names = await _db.InventoryItems.Where(i => ids.Contains(i.Id)).ToDictionaryAsync(i => i.Id, i => i.Name, cancellationToken);
                var short_ = increased.Where(i => stock.GetValueOrDefault(i.Key) < i.Value)
                    .Select(i => $"{names[i.Key]} (hay {stock.GetValueOrDefault(i.Key)}, pides {i.Value})").ToList();
                if (short_.Count > 0)
                {
                    throw new FluentValidation.ValidationException(new[] { new FluentValidation.Results.ValidationFailure("RequiredParts",
                        $"No hay existencias suficientes en la zona del equipo: {string.Join(", ", short_)}. Solo se pueden exigir piezas con stock.") });
                }
            }
        }
        foreach (var existing in current.Where(c => !wanted.ContainsKey(c.InventoryItemId)))
        {
            _db.TicketRequiredParts.Remove(existing);
        }
        foreach (var (itemId, quantity) in wanted)
        {
            var existing = current.FirstOrDefault(c => c.InventoryItemId == itemId);
            if (existing is not null)
            {
                existing.Quantity = quantity;
            }
            else
            {
                _db.TicketRequiredParts.Add(new TicketRequiredPart
                {
                    ServiceTicketId = ticket.Id, ClientId = ticket.ClientId, InventoryItemId = itemId, Quantity = quantity
                });
            }
        }
    }

    private async Task<ServiceTicketDto> ToDtoAsync(Guid id, CancellationToken cancellationToken) =>
        await Projected(_db).FirstAsync(t => t.Id == id, cancellationToken);

    private static IQueryable<ServiceTicketDto> Projected(IApplicationDbContext db) => ProjectedFrom(db.ServiceTickets);

    private static IQueryable<ServiceTicketDto> ProjectedFrom(IQueryable<ServiceTicket> query) =>
        query.Select(t => new ServiceTicketDto
        {
            Id = t.Id,
            ClientLocationId = t.ClientLocationId,
            ClientLocationName = t.ClientLocation.Name,
            ClientId = t.ClientLocation.ClientId,
            ClientName = t.ClientLocation.Client.Name,
            CityName = t.ClientLocation.City.Name,
            AssetId = t.AssetId,
            AssetBrandName = t.Asset != null ? t.Asset.AssetModel.AssetBrand.Name : null,
            AssetModel = t.Asset != null ? t.Asset.AssetModel.Name : null,
            AssetSerialNumber = t.Asset != null ? t.Asset.SerialNumber : null,
            AssetArea = t.Asset != null ? t.Asset.Area : null,
            AssetUnderContract = t.Asset != null
                && t.Asset.ContractAssets.Any(ca => ca.EndDate == null && ca.Contract.Status == ContractStatus.Activo),
            LastMeterReading = t.Asset != null
                ? t.Asset.MeterReadings.OrderByDescending(m => m.ReadingDate).Select(m => (long?)m.CounterValue).FirstOrDefault()
                : null,
            ExternalAssetBrand = t.ExternalAssetBrand,
            ExternalAssetModel = t.ExternalAssetModel,
            ExternalAssetCounter = t.ExternalAssetCounter,
            ReportedByUserId = t.ReportedByUserId,
            ReportedByUserName = t.ReportedByUser.FullName,
            Description = t.Description,
            Status = t.Status.ToString(),
            Priority = t.Priority.ToString(),
            TechnicianId = t.TechnicianId,
            TechnicianName = t.Technician != null ? t.Technician.User.FullName : null,
            ResolvedAt = t.ResolvedAt,
            ClosedAt = t.ClosedAt,
            ReopenReason = t.ReopenReason,
            ReopenedAt = t.ReopenedAt,
            AssetHasCounter = t.Asset != null && t.Asset.Type == AssetType.Impresora,
            CreatedAt = t.CreatedAt,
            RequiredParts = t.RequiredParts
                .OrderBy(rp => rp.InventoryItem.Name)
                .Select(rp => new TicketRequiredPartDto { ItemId = rp.InventoryItemId, ItemName = rp.InventoryItem.Name, Quantity = rp.Quantity })
                .ToList()
        });
}
