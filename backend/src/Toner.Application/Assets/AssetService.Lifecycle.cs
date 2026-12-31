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

// Ciclo de vida del equipo: cambios de estado y su historial.
public partial class AssetService
{
    public async Task<AssetDto> ChangeStatusAsync(
        Guid id,
        ChangeAssetStatusRequest request,
        Guid changedByUserId,
        CancellationToken cancellationToken = default)
    {
        await PrepareStatusChangeAsync(id, request, changedByUserId, cancellationToken);
        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(id, cancellationToken);
    }

    // Igual que ChangeStatusAsync pero sin guardar: deja el Asset trackeado y el AssetStatusLog en cola
    // para que el caller (ContractAssetService.AddAsync) los persista en el mismo SaveChangesAsync que su
    // propio ContractAsset, logrando una sola transacción implícita en vez de dos operaciones separadas.
    public async Task<Asset> PrepareStatusChangeAsync(
        Guid id,
        ChangeAssetStatusRequest request,
        Guid changedByUserId,
        CancellationToken cancellationToken = default)
    {
        var asset = await _db.Assets.FirstOrDefaultAsync(a => a.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(Asset), id);

        var newStatus = EnumParsing.ParseOrThrow<AssetLifecycleStatus>(request.NewStatus, nameof(request.NewStatus));

        if (!AllowedTransitions[asset.LifecycleStatus].Contains(newStatus))
        {
            throw new ConflictException($"No se puede pasar de '{asset.LifecycleStatus}' a '{newStatus}'.");
        }

        // Un activo vinculado a un contrato activo (ContractAsset sin EndDate) no puede pasar
        // directamente a Bodega ni a Dado de baja — hay que desvincularlo primero. Mientras esté
        // vinculado, la única transición que queda disponible es Mantenimiento. Decisión de producto
        // 2026-10-11: reemplaza el comportamiento anterior (pasar a Bodega cerraba el ContractAsset
        // solo, sin que nadie lo decidiera explícitamente) — y cierra, de paso, el hueco real en Dado
        // de baja, que hoy dejaba el ContractAsset abierto y el activo como si siguiera facturándose
        // a un cliente ya dado de baja.
        if (newStatus is AssetLifecycleStatus.EnBodega or AssetLifecycleStatus.DadoDeBaja)
        {
            // También mira el ChangeTracker local, no solo la BD: ContractAssetService.EndAsync llama
            // acá mismo en la misma operación en la que recién le puso EndDate al ContractAsset que se
            // está cerrando — ese cambio todavía no está guardado, así que la consulta a la BD lo
            // seguiría viendo como activo si no se descuenta acá (mismo patrón que el fix de
            // TechnicianAssets.Local del check-out — ver TechnicianCheckInService).
            var dbActiveContractAssetIds = await _db.ContractAssets
                .Where(ca => ca.AssetId == asset.Id && ca.EndDate == null)
                .Select(ca => ca.Id)
                .ToListAsync(cancellationToken);
            var hasActiveContract = dbActiveContractAssetIds.Any(contractAssetId =>
                _db.ContractAssets.Local.FirstOrDefault(ca => ca.Id == contractAssetId)?.EndDate is null);
            if (hasActiveContract)
            {
                throw new ConflictException(
                    $"El activo está vinculado a un contrato activo. Desvincúlalo del contrato antes de pasarlo a '{newStatus}'.");
            }
        }

        ApplyStatusChange(asset, request, newStatus, changedByUserId);

        // Instalarse (o cambiar de sede/estado) cambia qué técnicos lo cubren por zona. Sin guardar: el caller
        // confirma vínculo, estado y log en un solo SaveChangesAsync.
        await TechnicianAssetLinks.SyncForAssetAsync(_db, asset, cancellationToken);

        if (newStatus is AssetLifecycleStatus.EnBodega or AssetLifecycleStatus.DadoDeBaja)
        {
            // Ya no puede estar generando trabajo: ni en bodega ni dado de baja sigue bajo un contrato
            // (el chequeo de arriba lo garantiza), así que su cronograma de mantenimiento se pausa.
            // Se reactiva solo al reinstalarse (MaintenanceScheduleEngine.UpsertForInstallationAsync lo
            // reactiva explícitamente).
            var schedule = await _db.MaintenanceSchedules.FirstOrDefaultAsync(s => s.AssetId == asset.Id, cancellationToken);
            if (schedule is not null)
            {
                schedule.IsActive = false;
            }
        }

        return asset;
    }

    private void ApplyStatusChange(Asset asset, ChangeAssetStatusRequest request, AssetLifecycleStatus newStatus, Guid changedByUserId)
    {
        var previousStatus = asset.LifecycleStatus;

        if (newStatus == AssetLifecycleStatus.Instalado)
        {
            // Reinstalar tras mantenimiento (o confirmar una instalación que estaba Pendiente) conserva
            // la sede ya asignada si no se especifica una nueva; la primera instalación directa desde
            // EnBodega sí exige indicarla.
            var targetLocationId = request.ClientLocationId ?? asset.CurrentClientLocationId;
            if (targetLocationId is null)
            {
                throw new ConflictException("Debe indicar ClientLocationId para instalar el activo en una sede.");
            }

            if (string.IsNullOrWhiteSpace(request.Area))
            {
                throw new ConflictException("El área es obligatoria al instalar el activo.");
            }

            asset.CurrentClientLocationId = targetLocationId;
            asset.Area = request.Area.Trim();
        }
        else if (newStatus == AssetLifecycleStatus.PendienteInstalacion)
        {
            // A diferencia de Instalado, la sede acá SIEMPRE es la nueva indicada (nunca se reusa la
            // actual) — es un destino distinto, no una reinstalación en el mismo lugar.
            if (request.ClientLocationId is null)
            {
                throw new ConflictException("Debe indicar ClientLocationId para mover el activo a Pendiente de instalar.");
            }

            asset.CurrentClientLocationId = request.ClientLocationId;
            asset.Area = null;
        }
        else if (newStatus == AssetLifecycleStatus.EnBodega)
        {
            asset.CurrentClientLocationId = null;
            asset.Area = null;
        }

        asset.LifecycleStatus = newStatus;

        _db.AssetStatusLogs.Add(new AssetStatusLog
        {
            AssetId = asset.Id,
            // Captura al escribir DESPUÉS de la mutación de arriba: refleja a quién pertenece el activo
            // como RESULTADO de la transición. En una vuelta a bodega queda NULL y ningún cliente ve el
            // log — coherente, porque en ese mismo momento el activo también sale de su vista (fase 3b).
            ClientId = asset.ClientId,
            PreviousStatus = previousStatus,
            NewStatus = newStatus,
            ChangedByUserId = changedByUserId,
            Notes = request.Notes?.Trim()
        });
    }

    public async Task<PagedResult<AssetStatusLogDto>> GetStatusHistoryAsync(Guid id, string? cursor, int? pageSize, CancellationToken cancellationToken = default)
    {
        var assetExists = await _db.Assets.AnyAsync(a => a.Id == id, cancellationToken);
        if (!assetExists)
        {
            throw new NotFoundException(nameof(Asset), id);
        }

        var query = _db.AssetStatusLogs.Where(l => l.AssetId == id);

        var position = PageCursor.Decode(cursor);
        if (position is not null)
        {
            var (ts, lastId) = position.Value;
            query = query.Where(l => l.ChangedAt < ts || (l.ChangedAt == ts && l.Id.CompareTo(lastId) < 0));
        }

        return await query
            .OrderByDescending(l => l.ChangedAt).ThenByDescending(l => l.Id)
            .Select(l => new AssetStatusLogDto
            {
                Id = l.Id,
                PreviousStatus = l.PreviousStatus.ToString(),
                NewStatus = l.NewStatus.ToString(),
                ChangedAt = l.ChangedAt,
                ChangedByUserName = l.ChangedByUser != null ? l.ChangedByUser.FullName : null,
                Notes = l.Notes
            })
            .ToCursorPageAsync(pageSize, last => PageCursor.Encode(last.ChangedAt, last.Id), cancellationToken);
    }
}
