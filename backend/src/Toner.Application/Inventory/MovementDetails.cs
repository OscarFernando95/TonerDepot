using System.Globalization;
using Microsoft.EntityFrameworkCore;
using Toner.Application.Common.Interfaces;
using Toner.Application.Inventory.Dtos;
using Toner.Domain.Enums;

namespace Toner.Application.Inventory;

// A dónde fue (o de dónde vino) cada movimiento, en una frase corta. Se arma al consultar, a partir de lo que el
// movimiento ya guarda, así también lo tienen las descargas registradas antes de existir este detalle.
internal static class MovementDetails
{
    private static readonly CultureInfo Culture = CultureInfo.GetCultureInfo("es-CO");

    public static async Task FillMovementDetailsAsync(
        this IApplicationDbContext db, IReadOnlyList<InventoryMovementDto> movements, CancellationToken cancellationToken)
    {
        if (movements.Count == 0)
        {
            return;
        }

        var ids = movements.Select(m => m.Id).ToList();
        var links = await db.InventoryMovements
            .Where(m => ids.Contains(m.Id))
            .Select(m => new { m.Id, m.Type, m.TransferId, m.ClientId, m.AssetId, m.ServiceTicketId, m.MaintenanceOrderId, m.CounterValue })
            .ToListAsync(cancellationToken);

        var transferIds = links.Where(l => l.TransferId != null).Select(l => l.TransferId).ToList();
        var transferSides = await db.InventoryMovements
            .Where(m => m.TransferId != null && transferIds.Contains(m.TransferId))
            .Select(m => new
            {
                m.Id,
                m.TransferId,
                Location = m.InventoryLocation.Zone != null ? m.InventoryLocation.Zone.Name : (m.InventoryLocation.Name ?? "Bodega principal")
            })
            .ToListAsync(cancellationToken);

        var ticketIds = links.Where(l => l.ServiceTicketId != null).Select(l => l.ServiceTicketId!.Value).Distinct().ToList();
        var tickets = await db.ServiceTickets
            .Where(t => ticketIds.Contains(t.Id))
            .Select(t => new
            {
                t.Id,
                Site = t.ClientLocation.Client.Name + " – " + t.ClientLocation.Name,
                t.ExternalAssetBrand,
                t.ExternalAssetModel
            })
            .ToDictionaryAsync(t => t.Id, cancellationToken);

        var assetIds = links.Where(l => l.AssetId != null).Select(l => l.AssetId!.Value).Distinct().ToList();
        var assets = await db.Assets
            .Where(a => assetIds.Contains(a.Id))
            .Select(a => new { a.Id, Label = a.AssetModel.AssetBrand.Name + " " + a.AssetModel.Name + " (serie " + a.SerialNumber + ")" })
            .ToDictionaryAsync(a => a.Id, a => a.Label, cancellationToken);

        var clientIds = links.Where(l => l.ClientId != null).Select(l => l.ClientId!.Value).Distinct().ToList();
        var clients = await db.Clients
            .Where(c => clientIds.Contains(c.Id))
            .Select(c => new { c.Id, c.Name })
            .ToDictionaryAsync(c => c.Id, c => c.Name, cancellationToken);

        var byId = links.ToDictionary(l => l.Id);
        foreach (var movement in movements)
        {
            if (!byId.TryGetValue(movement.Id, out var link))
            {
                continue;
            }

            if (link.TransferId != null)
            {
                var other = transferSides.FirstOrDefault(s => s.TransferId == link.TransferId && s.Id != link.Id);
                if (other != null)
                {
                    movement.Detail = link.Type == InventoryMovementType.TraspasoSalida ? $"Enviado a {other.Location}" : $"Recibido de {other.Location}";
                }

                continue;
            }

            if (link.Type != InventoryMovementType.Consumo)
            {
                continue;
            }

            var ticket = link.ServiceTicketId is { } ticketId ? tickets.GetValueOrDefault(ticketId) : null;
            var recipient = ticket?.Site
                ?? (link.ClientId is { } clientId ? clients.GetValueOrDefault(clientId) : null);

            var sentence = "Entregado";
            if (!string.IsNullOrWhiteSpace(movement.CreatedByUserName)) sentence += $" por {movement.CreatedByUserName}";
            if (recipient != null) sentence += $" a {recipient}";

            var extra = new List<string>();
            if (link.AssetId is { } assetId && assets.TryGetValue(assetId, out var asset))
            {
                extra.Add(asset);
            }
            else if (ticket != null)
            {
                var external = string.Join(' ', new[] { ticket.ExternalAssetBrand, ticket.ExternalAssetModel }.Where(x => !string.IsNullOrWhiteSpace(x)));
                extra.Add(external.Length > 0 ? $"{external} (sin catalogar)" : "Equipo sin catalogar");
            }

            if (link.CounterValue is { } counter) extra.Add($"Contador {counter.ToString("N0", Culture)}");

            movement.Detail = extra.Count > 0 ? $"{sentence}\n{string.Join(" · ", extra)}" : sentence;
        }
    }
}
