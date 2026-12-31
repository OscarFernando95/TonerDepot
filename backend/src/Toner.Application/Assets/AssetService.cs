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

public partial class AssetService : IAssetService
{
    // Transiciones válidas del ciclo de vida. DadoDeBaja es terminal: ninguna transición sale de ahí.
    // PendienteInstalacion solo se alcanza desde EnBodega (vía ContractAssetService.AddAsync) — esto
    // además de reflejar la realidad operativa (no tiene sentido "despachar" un activo que ya está
    // instalado en otro lado) hace que vincular a un contrato un activo que no está en bodega falle solo
    // con la validación de esta tabla, sin necesitar un chequeo aparte en ContractAssetService.
    private static readonly Dictionary<AssetLifecycleStatus, AssetLifecycleStatus[]> AllowedTransitions = new()
    {
        [AssetLifecycleStatus.EnBodega] = new[]
        {
            AssetLifecycleStatus.Instalado, AssetLifecycleStatus.PendienteInstalacion, AssetLifecycleStatus.DadoDeBaja
        },
        [AssetLifecycleStatus.Instalado] = new[]
        {
            AssetLifecycleStatus.EnMantenimiento, AssetLifecycleStatus.EnBodega, AssetLifecycleStatus.DadoDeBaja
        },
        [AssetLifecycleStatus.EnMantenimiento] = new[]
        {
            AssetLifecycleStatus.Instalado, AssetLifecycleStatus.EnBodega, AssetLifecycleStatus.DadoDeBaja
        },
        [AssetLifecycleStatus.PendienteInstalacion] = new[]
        {
            AssetLifecycleStatus.Instalado, AssetLifecycleStatus.EnBodega
        },
        [AssetLifecycleStatus.DadoDeBaja] = Array.Empty<AssetLifecycleStatus>()
    };

    private readonly IApplicationDbContext _db;
    private readonly IMaintenanceScheduleEngine _scheduleEngine;
    private readonly IAssignmentEngine _assignmentEngine;

    public AssetService(IApplicationDbContext db, IMaintenanceScheduleEngine scheduleEngine, IAssignmentEngine assignmentEngine)
    {
        _db = db;
        _scheduleEngine = scheduleEngine;
        _assignmentEngine = assignmentEngine;
    }

    public async Task<AssetDto> CreateAsync(CreateAssetRequest request, CancellationToken cancellationToken = default)
    {
        var serialNumber = request.SerialNumber.Trim();

        var serialTaken = await _db.Assets.AnyAsync(a => a.SerialNumber == serialNumber, cancellationToken);
        if (serialTaken)
        {
            throw new ConflictException($"Ya existe un activo con número de serie '{serialNumber}'.");
        }

        var asset = new Asset
        {
            AssetModelId = request.AssetModelId,
            SerialNumber = serialNumber,
            Type = EnumParsing.ParseOrThrow<AssetType>(request.Type, nameof(request.Type)),
            LifecycleStatus = AssetLifecycleStatus.EnBodega
        };

        _db.Assets.Add(asset);
        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(asset.Id, cancellationToken);
    }

    public async Task<AssetDto> UpdateAsync(Guid id, UpdateAssetRequest request, CancellationToken cancellationToken = default)
    {
        var asset = await _db.Assets.FirstOrDefaultAsync(a => a.Id == id, cancellationToken)
            ?? throw new NotFoundException(nameof(Asset), id);

        var serialNumber = request.SerialNumber.Trim();
        var serialTaken = await _db.Assets.AnyAsync(a => a.SerialNumber == serialNumber && a.Id != id, cancellationToken);
        if (serialTaken)
        {
            throw new ConflictException($"Ya existe un activo con número de serie '{serialNumber}'.");
        }

        asset.AssetModelId = request.AssetModelId;
        asset.SerialNumber = serialNumber;
        asset.Type = EnumParsing.ParseOrThrow<AssetType>(request.Type, nameof(request.Type));

        await _db.SaveChangesAsync(cancellationToken);

        return await ToDtoAsync(id, cancellationToken);
    }

    private async Task<AssetDto> ToDtoAsync(Guid id, CancellationToken cancellationToken)
    {
        var dto = await Projected(_db).FirstAsync(a => a.Id == id, cancellationToken);
        dto.LastMeterReading = await GetLastMeterReadingAsync(id, cancellationToken);
        ApplyRetirement(dto);
        return dto;
    }

    // Estado frente al límite de alquiler del modelo, con el contador ya adjunto. Que el cliente no lo vea se resuelve donde
    // se arma su respuesta (ListAsync/GetByIdAsync): es información comercial interna.
    private static void ApplyRetirement(AssetDto asset)
    {
        var (status, until) = RentalRetirement.Evaluate(asset.RentalRetirementPrintThreshold, asset.RentalRetirementWarningPrints, asset.LastMeterReading);
        asset.RentalRetirementStatus = status;
        asset.PrintsUntilRetirement = until;
    }

    private static void HideRetirement(AssetDto asset)
    {
        asset.RentalRetirementPrintThreshold = null;
        asset.PrintsUntilRetirement = null;
        asset.RentalRetirementStatus = null;
    }

    private Task<long?> GetLastMeterReadingAsync(Guid assetId, CancellationToken cancellationToken) =>
        _db.MeterReadings
            .Where(m => m.AssetId == assetId)
            .OrderByDescending(m => m.ReadingDate)
            .Select(m => (long?)m.CounterValue)
            .FirstOrDefaultAsync(cancellationToken);

    private static IQueryable<AssetDto> Projected(IApplicationDbContext db) => ProjectedFrom(db.Assets);

    private static IQueryable<AssetDto> ProjectedFrom(IQueryable<Asset> query) =>
        query.Select(a => new AssetDto
        {
            Id = a.Id,
            AssetModelId = a.AssetModelId,
            AssetBrandName = a.AssetModel.AssetBrand.Name,
            Model = a.AssetModel.Name,
            SerialNumber = a.SerialNumber,
            Type = a.Type.ToString(),
            LifecycleStatus = a.LifecycleStatus.ToString(),
            Area = a.Area,
            CurrentClientLocationId = a.CurrentClientLocationId,
            CurrentClientLocationName = a.CurrentClientLocation != null ? a.CurrentClientLocation.Name : null,
            CurrentClientId = a.CurrentClientLocation != null ? a.CurrentClientLocation.Client.Id : (Guid?)null,
            CurrentClientName = a.CurrentClientLocation != null ? a.CurrentClientLocation.Client.Name : null,
            CityName = a.CurrentClientLocation != null ? a.CurrentClientLocation.City.Name : null,
            // A lo sumo un ContractAsset activo por activo (invariante que ya valida ContractAssetService.AddAsync),
            // así que este FirstOrDefault no depende de ningún orden — no hay ambigüedad de cuál "primero" elegir.
            ActiveContractId = a.ContractAssets.Where(ca => ca.EndDate == null).Select(ca => (Guid?)ca.ContractId).FirstOrDefault(),
            RentalRetirementPrintThreshold = a.AssetModel.RentalRetirementPrintThreshold,
            RentalRetirementWarningPrints = a.AssetModel.RentalRetirementWarningPrints,
            CreatedAt = a.CreatedAt
        });
}
