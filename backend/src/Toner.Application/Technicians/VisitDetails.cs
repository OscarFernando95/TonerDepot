using Microsoft.EntityFrameworkCore;
using Toner.Application.Common.Interfaces;
using Toner.Application.Technicians.Dtos;
using Toner.Domain.Enums;

namespace Toner.Application.Technicians;

// Completa una página de visitas con el detalle para auditoría: cliente, sede, equipo, trabajo, contador y firma.
// Una consulta por tipo de dato para toda la página (nunca una por visita).
internal static class VisitDetails
{
    // El contador se guarda al cerrar la visita: su CreatedAt puede quedar unos instantes después de EndTime.
    private static readonly TimeSpan SaveMargin = TimeSpan.FromMinutes(1);

    public static async Task FillAsync(
        IApplicationDbContext db, Guid technicianId, IReadOnlyList<TimeLogDto> visits, CancellationToken cancellationToken)
    {
        if (visits.Count == 0) return;

        var logIds = visits.Select(v => v.Id).ToList();
        var ticketIds = visits.Where(v => v.ServiceTicketId != null).Select(v => v.ServiceTicketId!.Value).Distinct().ToList();
        var orderIds = visits.Where(v => v.MaintenanceOrderId != null).Select(v => v.MaintenanceOrderId!.Value).Distinct().ToList();

        var tickets = await db.ServiceTickets
            .Where(t => ticketIds.Contains(t.Id))
            .Select(t => new
            {
                t.Id,
                t.AssetId,
                t.Description,
                t.Status,
                t.Priority,
                ClientName = t.ClientLocation.Client.Name,
                LocationName = t.ClientLocation.Name,
                t.ClientLocation.Address,
                CityName = t.ClientLocation.City.Name,
                ReportedByName = t.ReportedByUser.FullName,
                t.ExternalAssetBrand,
                t.ExternalAssetModel,
                t.ExternalAssetCounter
            })
            .ToDictionaryAsync(t => t.Id, cancellationToken);

        var orders = await db.MaintenanceOrders
            .Where(o => orderIds.Contains(o.Id))
            .Select(o => new { o.Id, o.AssetId, o.ClientId, o.Description, o.Status })
            .ToDictionaryAsync(o => o.Id, cancellationToken);

        foreach (var visit in visits)
        {
            if (visit.ServiceTicketId is { } ticketId && tickets.TryGetValue(ticketId, out var ticket)) visit.AssetId = ticket.AssetId;
            else if (visit.MaintenanceOrderId is { } orderId && orders.TryGetValue(orderId, out var order)) visit.AssetId = order.AssetId;
        }

        var assetIds = visits.Where(v => v.AssetId != null).Select(v => v.AssetId!.Value).Distinct().ToList();
        var assets = await db.Assets
            .Where(a => assetIds.Contains(a.Id))
            .Select(a => new
            {
                a.Id,
                Brand = a.AssetModel.AssetBrand.Name,
                Model = a.AssetModel.Name,
                a.SerialNumber,
                a.Area,
                a.ClientId,
                ClientName = a.CurrentClientLocation != null ? a.CurrentClientLocation.Client.Name : null,
                LocationName = a.CurrentClientLocation != null ? a.CurrentClientLocation.Name : null,
                Address = a.CurrentClientLocation != null ? a.CurrentClientLocation.Address : null,
                CityName = a.CurrentClientLocation != null ? a.CurrentClientLocation.City.Name : null
            })
            .ToDictionaryAsync(a => a.Id, cancellationToken);

        // Cliente capturado en la visita: el equipo pudo cambiar de cliente después.
        var logClients = await db.TimeLogs
            .Where(tl => logIds.Contains(tl.Id))
            .Select(tl => new { tl.Id, tl.ClientId })
            .ToDictionaryAsync(tl => tl.Id, tl => tl.ClientId, cancellationToken);
        var clientIds = logClients.Values.Concat(orders.Values.Select(o => (Guid?)o.ClientId))
            .Where(id => id != null).Select(id => id!.Value).Distinct().ToList();
        var clientNames = await db.Clients
            .Where(c => clientIds.Contains(c.Id))
            .Select(c => new { c.Id, c.Name })
            .ToDictionaryAsync(c => c.Id, c => c.Name, cancellationToken);

        var evidences = await db.Evidences
            .Where(e => e.TimeLogId != null && logIds.Contains(e.TimeLogId.Value))
            .Select(e => new { TimeLogId = e.TimeLogId!.Value, e.Kind, e.SignerName, e.SignerRole, e.UploadedAt })
            .ToListAsync(cancellationToken);
        var evidencesByLog = evidences.ToLookup(e => e.TimeLogId);

        var userId = await db.Technicians.Where(t => t.Id == technicianId).Select(t => t.UserId).FirstAsync(cancellationToken);
        var from = visits.Min(v => v.StartTime);
        var to = visits.Max(v => v.EndTime ?? v.StartTime) + SaveMargin;
        var readings = await db.MeterReadings
            .Where(m => assetIds.Contains(m.AssetId) && m.RegisteredByUserId == userId && m.CreatedAt >= from && m.CreatedAt <= to)
            .Select(m => new { m.AssetId, m.CounterValue, m.CreatedAt })
            .ToListAsync(cancellationToken);

        foreach (var visit in visits)
        {
            var asset = visit.AssetId is { } assetId ? assets.GetValueOrDefault(assetId) : null;
            var clientId = logClients.GetValueOrDefault(visit.Id);

            if (visit.ServiceTicketId is { } ticketId)
            {
                visit.WorkType = "Ticket";
                if (tickets.TryGetValue(ticketId, out var ticket))
                {
                    visit.ClientName = ticket.ClientName;
                    visit.ClientLocationName = ticket.LocationName;
                    visit.ClientLocationAddress = ticket.Address;
                    visit.CityName = ticket.CityName;
                    visit.WorkDescription = ticket.Description;
                    visit.WorkStatus = ticket.Status.ToString();
                    visit.Priority = ticket.Priority.ToString();
                    visit.ReportedByName = ticket.ReportedByName;
                    visit.AssetBrandName = ticket.ExternalAssetBrand;
                    visit.AssetModel = ticket.ExternalAssetModel;
                    if (asset is null) visit.CounterValue = ticket.ExternalAssetCounter;
                }
            }
            else
            {
                if (visit.MaintenanceOrderId is { } orderId)
                {
                    visit.WorkType = "Mantenimiento";
                    if (orders.TryGetValue(orderId, out var order))
                    {
                        clientId = order.ClientId;
                        visit.WorkDescription = order.Description;
                        visit.WorkStatus = order.Status.ToString();
                    }
                }
                else
                {
                    visit.WorkType = "Instalacion";
                }

                visit.ClientName = clientId is { } id ? clientNames.GetValueOrDefault(id) : asset?.ClientName;
                // La sede es la actual del equipo: solo vale si sigue con el mismo cliente.
                if (asset is not null && (clientId is null || asset.ClientId == clientId))
                {
                    visit.ClientLocationName = asset.LocationName;
                    visit.ClientLocationAddress = asset.Address;
                    visit.CityName = asset.CityName;
                }
            }

            if (asset is not null)
            {
                visit.AssetBrandName = asset.Brand;
                visit.AssetModel = asset.Model;
                visit.AssetSerialNumber = asset.SerialNumber;
                visit.AssetArea = asset.Area;

                var until = (visit.EndTime ?? visit.StartTime) + SaveMargin;
                visit.CounterValue = readings
                    .Where(r => r.AssetId == asset.Id && r.CreatedAt >= visit.StartTime && r.CreatedAt <= until)
                    .OrderByDescending(r => r.CreatedAt)
                    .Select(r => (long?)r.CounterValue)
                    .FirstOrDefault();
            }

            var signature = evidencesByLog[visit.Id]
                .Where(e => e.Kind == EvidenceKind.Firma)
                .OrderByDescending(e => e.UploadedAt)
                .FirstOrDefault();
            visit.SignerName = signature?.SignerName;
            visit.SignerRole = signature?.SignerRole;
            visit.PhotoCount = evidencesByLog[visit.Id].Count(e => e.Kind != EvidenceKind.Firma);
        }
    }
}
