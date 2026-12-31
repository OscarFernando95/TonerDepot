using Microsoft.EntityFrameworkCore;
using Toner.Application.Assets.Dtos;
using Toner.Application.Assignment;
using Toner.Application.Common;
using Toner.Application.Common.Paging;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Interfaces;
using Toner.Application.Technicians;
using Toner.Application.Maintenance;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Assets;

// Lecturas de contador.
public partial class AssetService
{
    public async Task<MeterReadingDto> AddMeterReadingAsync(
        Guid id,
        CreateMeterReadingRequest request,
        RequestingUser requestingUser,
        CancellationToken cancellationToken = default)
    {
        var assetExists = await _db.Assets.AnyAsync(a => a.Id == id, cancellationToken);
        if (!assetExists)
        {
            throw new NotFoundException(nameof(Asset), id);
        }

        var registeredByUserId = requestingUser.UserId;

        var lastReading = await _db.MeterReadings
            .Where(m => m.AssetId == id)
            .OrderByDescending(m => m.ReadingDate)
            .FirstOrDefaultAsync(cancellationToken);

        if (lastReading is not null && request.CounterValue < lastReading.CounterValue)
        {
            throw new ConflictException(
                $"La lectura ({request.CounterValue}) no puede ser menor a la última registrada ({lastReading.CounterValue}).");
        }

        var reading = new MeterReading
        {
            AssetId = id,
            // Captura al escribir desde el activo. Nullable: hoy se puede registrar una lectura de un
            // activo en bodega (este método solo comprueba que exista, no su LifecycleStatus), y esa
            // lectura no pertenece a ningún cliente — fail-closed (fase 3b).
            ClientId = await _db.Assets.Where(a => a.Id == id).Select(a => a.ClientId).FirstOrDefaultAsync(cancellationToken),
            ReadingDate = request.ReadingDate ?? DateTime.UtcNow,
            CounterValue = request.CounterValue,
            RegisteredByUserId = registeredByUserId
        };

        _db.MeterReadings.Add(reading);

        var order = await _scheduleEngine.EvaluateAsync(id, request.CounterValue, reading.ReadingDate, cancellationToken);

        // La asignación corre ANTES del SaveChanges, sobre la orden todavía sin guardar: lectura,
        // orden y asignación caen en un único commit. Antes eran dos, y si el segundo fallaba
        // quedaba una orden Pendiente huérfana que además bloquea para siempre la generación de
        // órdenes de ese cronograma — EvaluateAllDueAsync salta los que ya tienen orden abierta
        // (CODE_QUALITY_AUDIT.md hallazgo #8).
        if (order is not null)
        {
            await _assignmentEngine.AssignMaintenanceOrderAsync(order, cancellationToken);
        }

        await _db.SaveChangesAsync(cancellationToken);

        return await _db.MeterReadings
            .Where(m => m.Id == reading.Id)
            .Select(m => new MeterReadingDto
            {
                Id = m.Id,
                AssetId = m.AssetId,
                ReadingDate = m.ReadingDate,
                CounterValue = m.CounterValue,
                RegisteredByUserName = m.RegisteredByUser != null ? m.RegisteredByUser.FullName : null
            })
            .FirstAsync(cancellationToken);
    }

    public async Task<PagedResult<MeterReadingDto>> GetMeterReadingsAsync(Guid id, string? cursor, int? pageSize, CancellationToken cancellationToken = default)
    {
        var assetExists = await _db.Assets.AnyAsync(a => a.Id == id, cancellationToken);
        if (!assetExists)
        {
            throw new NotFoundException(nameof(Asset), id);
        }

        var query = _db.MeterReadings.Where(m => m.AssetId == id);

        var position = PageCursor.Decode(cursor);
        if (position is not null)
        {
            var (ts, lastId) = position.Value;
            query = query.Where(m => m.ReadingDate < ts || (m.ReadingDate == ts && m.Id.CompareTo(lastId) < 0));
        }

        return await query
            .OrderByDescending(m => m.ReadingDate).ThenByDescending(m => m.Id)
            .Select(m => new MeterReadingDto
            {
                Id = m.Id,
                AssetId = m.AssetId,
                ReadingDate = m.ReadingDate,
                CounterValue = m.CounterValue,
                RegisteredByUserName = m.RegisteredByUser != null ? m.RegisteredByUser.FullName : null
            })
            .ToCursorPageAsync(pageSize, last => PageCursor.Encode(last.ReadingDate, last.Id), cancellationToken);
    }

    public async Task<PagedResult<MeterReadingAssetDto>> ListForMeterReadingAsync(
        RequestingUser requestingUser, int? page, int? pageSize, MeterReadingListFilter? filter = null, CancellationToken cancellationToken = default)
    {
        var query = _db.Assets.Where(a => a.LifecycleStatus == AssetLifecycleStatus.Instalado);

        // Admin/Coordinador ven todos los activos instalados. Un Técnico ve aquí SOLO el caso
        // excepcional: activos vinculados a mano por un admin que quedan FUERA de su zona de cobertura
        // (ej. revisar una máquina ajena a petición de un admin) — decisión de producto 2026-10-11. Los
        // activos instalados dentro de su propia zona ya se vinculan solos al asignarle la zona (ver
        // TechnicianService.LinkInstalledAssetsInZonesAsync) y se listan en
        // ListForMeterReadingByCoverageAsync; se excluyen aquí para no duplicarlos entre las dos listas.
        if (requestingUser.IsTechnician)
        {
            var technicianId = requestingUser.TechnicianId
                ?? throw new ForbiddenException("Tu usuario no tiene un técnico asociado.");

            query = query.Where(a => a.TechnicianAssets.Any(ta => ta.TechnicianId == technicianId)
                && !(a.CurrentClientLocation != null
                    && a.CurrentClientLocation.City.Zone != null
                    && a.CurrentClientLocation.City.Zone.TechnicianZones.Any(tz => tz.TechnicianId == technicianId)));
        }

        return await ProjectMeterReadingAssetsAsync(query, page, pageSize, filter, cancellationToken);
    }

    // Respaldo cuando el técnico titular de un activo no está disponible (vacaciones, incapacidad,
    // renuncia/despido): además de sus activos vinculados explícitamente (ListForMeterReadingAsync),
    // un técnico puede ver y registrar lecturas de TODOS los activos instalados en las ciudades de su
    // cobertura (TechnicianCoverage), estén o no vinculados a él o a otro técnico — decisión de
    // producto 2026-09-28. La vinculación explícita sigue siendo la lista "principal"; esta es una
    // pestaña de respaldo separada en la app, nunca se fusionan las dos. Solo tiene sentido para
    // Técnico — Admin/Coordinador ya ven todo en ListForMeterReadingAsync.
    public async Task<PagedResult<MeterReadingAssetDto>> ListForMeterReadingByCoverageAsync(
        RequestingUser requestingUser, int? page, int? pageSize, MeterReadingListFilter? filter = null, CancellationToken cancellationToken = default)
    {
        var technicianId = requestingUser.TechnicianId
            ?? throw new ForbiddenException("Tu usuario no tiene un técnico asociado.");

        var query = _db.Assets.Where(a =>
            a.LifecycleStatus == AssetLifecycleStatus.Instalado &&
            a.CurrentClientLocation != null &&
            a.CurrentClientLocation.City.Zone != null &&
            a.CurrentClientLocation.City.Zone.TechnicianZones.Any(tz => tz.TechnicianId == technicianId));

        return await ProjectMeterReadingAssetsAsync(query, page, pageSize, filter, cancellationToken);
    }

    // Compartido por ListForMeterReadingAsync y ListForMeterReadingByCoverageAsync — solo cambia el
    // filtro previo (por vínculo explícito vs. por cobertura de ciudad), la proyección y el adjunto de
    // última lectura son idénticos.
    private async Task<PagedResult<MeterReadingAssetDto>> ProjectMeterReadingAssetsAsync(
        IQueryable<Asset> query, int? page, int? pageSize, MeterReadingListFilter? filter, CancellationToken cancellationToken)
    {
        // Filtros del servidor (AUDIT.md H-11), sobre la entidad y ANTES de paginar. Van después del alcance del rol
        // (el `query` que llega ya lo trae), así que son un AND: pasar otro clientId/ciudad nunca amplía lo visible.
        if (filter is not null)
        {
            if (filter.CityId is { } cityId)
            {
                query = query.Where(a => a.CurrentClientLocation != null && a.CurrentClientLocation.CityId == cityId);
            }

            if (filter.ClientId is { } clientId)
            {
                query = query.Where(a => a.CurrentClientLocation != null && a.CurrentClientLocation.ClientId == clientId);
            }

            if (!string.IsNullOrWhiteSpace(filter.Search))
            {
                var term = filter.Search.Trim().ToLower();
                query = query.Where(a =>
                    a.SerialNumber.ToLower().Contains(term)
                    || a.AssetModel.Name.ToLower().Contains(term)
                    || a.AssetModel.AssetBrand.Name.ToLower().Contains(term)
                    || (a.CurrentClientLocation != null
                        && (a.CurrentClientLocation.Name.ToLower().Contains(term)
                            || a.CurrentClientLocation.Client.Name.ToLower().Contains(term)
                            || a.CurrentClientLocation.City.Name.ToLower().Contains(term))));
            }
        }

        var result = await query
            .Select(a => new MeterReadingAssetDto
            {
                AssetId = a.Id,
                AssetBrandName = a.AssetModel.AssetBrand.Name,
                Model = a.AssetModel.Name,
                SerialNumber = a.SerialNumber,
                ClientId = a.CurrentClientLocation != null ? a.CurrentClientLocation.Client.Id : (Guid?)null,
                ClientName = a.CurrentClientLocation != null ? a.CurrentClientLocation.Client.Name : null,
                ClientLocationName = a.CurrentClientLocation != null ? a.CurrentClientLocation.Name : null,
                Area = a.Area,
                CityName = a.CurrentClientLocation != null ? a.CurrentClientLocation.City.Name : null,
                RentalRetirementPrintThreshold = a.AssetModel.RentalRetirementPrintThreshold,
                RentalRetirementWarningPrints = a.AssetModel.RentalRetirementWarningPrints
            })
            // Desempate por AssetId: sin él, paginar por offset con ClientName repetido repite o salta filas.
            .OrderBy(a => a.ClientName).ThenBy(a => a.SerialNumber).ThenBy(a => a.AssetId)
            .ToOffsetPageAsync(page, pageSize, cancellationToken);

        if (result.Items.Count > 0)
        {
            var assetIds = result.Items.Select(i => i.AssetId).ToList();
            var lastByAsset = await MeterReadingQueries.GetLastReadingsByAssetAsync(_db, assetIds, cancellationToken);

            var toner = await _db.InventoryMovements
                .Where(m => m.AssetId != null && assetIds.Contains(m.AssetId.Value)
                    && m.Type == InventoryMovementType.Consumo && m.InventoryItem.Category == InventoryCategory.Toner)
                .Select(m => new { AssetId = m.AssetId!.Value, m.OccurredAt, m.CounterValue, Units = -m.Delta, Delivered = m.DeliveredToUser == true, ItemName = m.InventoryItem.Name })
                .ToListAsync(cancellationToken);
            var since = DateTime.UtcNow.AddDays(-90);
            var tonerByAsset = toner.GroupBy(t => t.AssetId).ToDictionary(g => g.Key, g => g.ToList());

            foreach (var item in result.Items)
            {
                item.LastMeterReading = lastByAsset.TryGetValue(item.AssetId, out var value) ? value : null;
                (item.RentalRetirementStatus, item.PrintsUntilRetirement) =
                    RentalRetirement.Evaluate(item.RentalRetirementPrintThreshold, item.RentalRetirementWarningPrints, item.LastMeterReading);

                if (tonerByAsset.TryGetValue(item.AssetId, out var events))
                {
                    var last = events.OrderByDescending(e => e.OccurredAt).First();
                    item.LastTonerAt = last.OccurredAt;
                    item.LastTonerCounter = last.CounterValue;
                    item.LastTonerDeliveredToUser = last.Delivered;
                    item.LastTonerItemName = last.ItemName;
                    item.TonerUnitsLast90Days = events.Where(e => e.OccurredAt >= since).Sum(e => e.Units);
                }
            }
        }

        return result;
    }
}
