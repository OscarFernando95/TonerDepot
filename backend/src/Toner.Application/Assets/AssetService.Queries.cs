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

// Listados y detalle de equipos.
public partial class AssetService
{
    public async Task<PagedResult<AssetDto>> ListAsync(
        RequestingUser requestingUser, int? page, int? pageSize, AssetListFilter? filter = null, CancellationToken cancellationToken = default)
    {
        var query = _db.Assets.AsQueryable();

        if (!requestingUser.IsStaff)
        {
            // Un Cliente solo ve activos instalados en alguna de sus sedes ahora mismo.
            var clientId = requestingUser.RequireClientId();
            query = query.Where(a => a.CurrentClientLocation != null && a.CurrentClientLocation.Client.Id == clientId);

            var allowedLocations = await _db.AllowedLocationIdsAsync(requestingUser, cancellationToken);
            if (allowedLocations is not null)
            {
                query = query.Where(a => a.CurrentClientLocationId != null && allowedLocations.Contains(a.CurrentClientLocationId.Value));
            }
        }

        // Filtros del servidor (AUDIT.md H-11), sobre la entidad y ANTES de paginar. Van DESPUÉS del alcance del rol,
        // así que son un AND: pasar el clientId de otro nunca amplía lo que ve un Cliente.
        if (filter is not null)
        {
            if (!string.IsNullOrWhiteSpace(filter.Status))
            {
                var status = EnumParsing.ParseOrThrow<AssetLifecycleStatus>(filter.Status, nameof(filter.Status));
                query = query.Where(a => a.LifecycleStatus == status);
            }

            if (filter.ClientLocationId is { } locationId)
            {
                query = query.Where(a => a.CurrentClientLocationId == locationId);
            }

            if (filter.CityId is { } cityId)
            {
                query = query.Where(a => a.CurrentClientLocation != null && a.CurrentClientLocation.CityId == cityId);
            }

            if (filter.ClientId is { } clientIdFilter)
            {
                query = query.Where(a => a.CurrentClientLocation != null && a.CurrentClientLocation.ClientId == clientIdFilter);
            }

            if (!string.IsNullOrWhiteSpace(filter.Search))
            {
                var term = filter.Search.Trim().ToLower();
                query = query.Where(a =>
                    a.SerialNumber.ToLower().Contains(term)
                    || a.AssetModel.Name.ToLower().Contains(term)
                    || a.AssetModel.AssetBrand.Name.ToLower().Contains(term)
                    || (a.Area != null && a.Area.ToLower().Contains(term))
                    || (a.CurrentClientLocation != null
                        && (a.CurrentClientLocation.Name.ToLower().Contains(term)
                            || a.CurrentClientLocation.Client.Name.ToLower().Contains(term)
                            || a.CurrentClientLocation.City.Name.ToLower().Contains(term))));
            }
        }

        // La paginación va ANTES de adjuntar las últimas lecturas: así el trabajo extra se hace solo
        // sobre la página, no sobre el listado completo. Desempate por Id: sin él, paginar por offset con marca y
        // modelo repetidos repite o salta filas.
        var result = await ProjectedFrom(query)
            .OrderBy(a => a.AssetBrandName).ThenBy(a => a.Model).ThenBy(a => a.SerialNumber).ThenBy(a => a.Id)
            .ToOffsetPageAsync(page, pageSize, cancellationToken);

        await AttachLastMeterReadingsAsync(result.Items, cancellationToken);
        if (!requestingUser.IsClient)
        {
            await AttachInstallingTechniciansAsync(result.Items, cancellationToken);
        }

        if (requestingUser.IsClient)
        {
            foreach (var item in result.Items)
            {
                item.ActiveContractId = null;
                HideRetirement(item);
            }
        }

        return result;
    }

    // Instalación en curso = visita abierta (check-in sin check-out) sobre un equipo todavía pendiente de instalar.
    private async Task AttachInstallingTechniciansAsync(IReadOnlyList<AssetDto> items, CancellationToken cancellationToken)
    {
        var pendingIds = items
            .Where(i => i.LifecycleStatus == nameof(AssetLifecycleStatus.PendienteInstalacion))
            .Select(i => i.Id)
            .ToList();
        if (pendingIds.Count == 0)
        {
            return;
        }

        var open = await _db.TimeLogs
            .Where(t => t.EndTime == null && t.AssetId != null && pendingIds.Contains(t.AssetId.Value))
            .Select(t => new { AssetId = t.AssetId!.Value, t.Technician.User.FullName })
            .ToListAsync(cancellationToken);

        foreach (var item in items)
        {
            var names = open.Where(o => o.AssetId == item.Id).Select(o => ShortName(o.FullName)).Order().ToList();
            item.InstallingTechnicianName = names.Count == 0 ? null : string.Join(", ", names);
        }
    }

    // El nombre se guarda en un solo campo. Con cuatro palabras o más se asume "nombre nombre apellido apellido"
    // (primera y tercera); con menos, las dos primeras.
    public static string ShortName(string fullName)
    {
        var parts = fullName.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return parts.Length switch
        {
            0 => string.Empty,
            1 => parts[0],
            2 or 3 => $"{parts[0]} {parts[1]}",
            _ => $"{parts[0]} {parts[2]}"
        };
    }

    private async Task AttachLastMeterReadingsAsync(IReadOnlyList<AssetDto> items, CancellationToken cancellationToken)
    {
        if (items.Count == 0)
        {
            return;
        }

        var assetIds = items.Select(i => i.Id).ToList();
        var lastByAsset = await MeterReadingQueries.GetLastReadingsByAssetAsync(_db, assetIds, cancellationToken);

        foreach (var item in items)
        {
            item.LastMeterReading = lastByAsset.TryGetValue(item.Id, out var value) ? value : null;
            ApplyRetirement(item);
        }
    }

    public async Task<AssetDto> GetByIdAsync(RequestingUser requestingUser, Guid id, CancellationToken cancellationToken = default)
    {
        var asset = await Projected(_db).FirstOrDefaultAsync(a => a.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(Asset), id);

        if (!requestingUser.IsStaff && asset.CurrentClientLocationId is null)
        {
            throw new ForbiddenException("Este activo no está instalado en ninguna de tus sedes.");
        }

        if (!requestingUser.IsStaff)
        {
            var clientId = requestingUser.RequireClientId();
            // El DTO ya proyectado trae CurrentClientId — evita repetir la consulta que Projected()
            // acaba de resolver (CODE_QUALITY_AUDIT.md hallazgo #26).
            if (asset.CurrentClientId != clientId)
            {
                throw new ForbiddenException("Este activo no está instalado en ninguna de tus sedes.");
            }

            var allowedLocations = await _db.AllowedLocationIdsAsync(requestingUser, cancellationToken);
            if (allowedLocations is not null && !allowedLocations.Contains(asset.CurrentClientLocationId!.Value))
            {
                throw new ForbiddenException("Este activo no está instalado en ninguna de tus sedes.");
            }
        }

        asset.LastMeterReading = await GetLastMeterReadingAsync(id, cancellationToken);
        ApplyRetirement(asset);

        // El cliente no ve nada de contratos: ni su existencia.
        if (requestingUser.IsClient)
        {
            asset.ActiveContractId = null;
            HideRetirement(asset);
        }

        return asset;
    }

    public async Task<PagedResult<PendingInstallationDto>> ListPendingInstallationsAsync(Guid technicianId, int? page, int? pageSize, CancellationToken cancellationToken = default)
    {
        var coveredCityIds = await _db.CoveredCityIds(technicianId).ToListAsync(cancellationToken);

        if (coveredCityIds.Count == 0)
        {
            return PagedResultFactory.Empty<PendingInstallationDto>(pageSize);
        }

        var result = await _db.Assets
            .Where(a => a.LifecycleStatus == AssetLifecycleStatus.PendienteInstalacion
                && a.CurrentClientLocation != null
                && coveredCityIds.Contains(a.CurrentClientLocation.CityId))
            .Select(a => new PendingInstallationDto
            {
                AssetId = a.Id,
                AssetBrandName = a.AssetModel.AssetBrand.Name,
                Model = a.AssetModel.Name,
                SerialNumber = a.SerialNumber,
                ClientId = a.CurrentClientLocation!.Client.Id,
                ClientName = a.CurrentClientLocation!.Client.Name,
                ClientLocationId = a.CurrentClientLocation!.Id,
                ClientLocationName = a.CurrentClientLocation!.Name,
                CityName = a.CurrentClientLocation!.City.Name,
                Area = a.Area
            })
            .OrderBy(p => p.ClientName)
            .ToOffsetPageAsync(page, pageSize, cancellationToken);

        var pending = result.Items;
        if (pending.Count == 0)
        {
            return result;
        }

        var assetIds = pending.Select(p => p.AssetId).ToList();
        var activeContractLinks = await _db.ContractAssets
            .Where(ca => assetIds.Contains(ca.AssetId) && ca.EndDate == null)
            .Select(ca => new { ca.AssetId, ca.ContractId })
            .ToListAsync(cancellationToken);

        var contractByAsset = activeContractLinks.ToDictionary(l => l.AssetId, l => l.ContractId);

        var contractIds = activeContractLinks.Select(l => l.ContractId).Distinct().ToList();
        var contractDatesById = await _db.Contracts
            .Where(c => contractIds.Contains(c.Id))
            .Select(c => new { c.Id, c.StartDate, c.EndDate })
            .ToDictionaryAsync(c => c.Id, cancellationToken);

        // Un check-in abierto de CUALQUIER técnico (no solo el que consulta) marca el activo como tomado —
        // evita que un segundo técnico intente el check-in y solo se entere del conflicto al fallar.
        var takenAssetIds = await _db.TimeLogs
            .Where(tl => tl.AssetId != null && assetIds.Contains(tl.AssetId!.Value) && tl.EndTime == null)
            .Select(tl => tl.AssetId!.Value)
            .ToListAsync(cancellationToken);
        var takenSet = takenAssetIds.ToHashSet();

        var lastReadingByAsset = await MeterReadingQueries.GetLastReadingsByAssetAsync(_db, assetIds, cancellationToken);

        foreach (var item in pending)
        {
            item.LastMeterReading = lastReadingByAsset.TryGetValue(item.AssetId, out var lastReading) ? lastReading : null;
            item.ContractId = contractByAsset.TryGetValue(item.AssetId, out var contractId) ? contractId : null;
            if (item.ContractId.HasValue && contractDatesById.TryGetValue(item.ContractId.Value, out var contractDates))
            {
                item.ContractStartDate = contractDates.StartDate;
                item.ContractEndDate = contractDates.EndDate;
            }
            item.TakenByAnotherTechnician = takenSet.Contains(item.AssetId);
        }

        return result;
    }
}
