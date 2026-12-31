using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.ChangeTracking;
using Toner.Domain.Entities;

namespace Toner.Application.Common.Interfaces;

// Abstrae el DbContext para que Application no dependa de Npgsql/EF Core Design.
// Se amplía con más DbSet a medida que cada módulo del MVP los necesita.
public interface IApplicationDbContext
{
    // Para descartar lo pendiente de un guardado que falló y reintentar (ver MaintenanceScheduleEvaluationJob).
    ChangeTracker ChangeTracker { get; }

    DbSet<Role> Roles { get; }
    DbSet<User> Users { get; }
    DbSet<UserSession> UserSessions { get; }
    DbSet<DeviceToken> DeviceTokens { get; }
    DbSet<Evidence> Evidences { get; }
    DbSet<TechnicianWorkInterval> TechnicianWorkIntervals { get; }
    DbSet<TechnicianTimeOff> TechnicianTimeOffs { get; }
    DbSet<CompanyHolidayOverride> CompanyHolidayOverrides { get; }
    DbSet<City> Cities { get; }
    DbSet<Client> Clients { get; }
    DbSet<ClientLocation> ClientLocations { get; }
    DbSet<Technician> Technicians { get; }
    DbSet<InventoryItem> InventoryItems { get; }
    DbSet<InventoryLocation> InventoryLocations { get; }
    DbSet<InventoryMovement> InventoryMovements { get; }
    DbSet<PartRequest> PartRequests { get; }
    DbSet<TicketRequiredPart> TicketRequiredParts { get; }
    DbSet<InventoryItemModel> InventoryItemModels { get; }
    DbSet<BrandBaseItem> BrandBaseItems { get; }
    DbSet<ModelBaseItem> ModelBaseItems { get; }
    DbSet<Zone> Zones { get; }
    DbSet<TechnicianZone> TechnicianZones { get; }
    DbSet<TechnicianAsset> TechnicianAssets { get; }
    DbSet<UserClientLocation> UserClientLocations { get; }
    DbSet<MaintenanceOrderComment> MaintenanceOrderComments { get; }
    DbSet<AssetBrand> AssetBrands { get; }
    DbSet<AssetModel> AssetModels { get; }
    DbSet<Asset> Assets { get; }
    DbSet<AssetStatusLog> AssetStatusLogs { get; }
    DbSet<Contract> Contracts { get; }
    DbSet<ContractAsset> ContractAssets { get; }
    DbSet<MeterReading> MeterReadings { get; }
    DbSet<MaintenanceSchedule> MaintenanceSchedules { get; }
    DbSet<MaintenanceOrder> MaintenanceOrders { get; }
    DbSet<ServiceTicket> ServiceTickets { get; }
    DbSet<AssignmentHistory> AssignmentHistories { get; }
    DbSet<TimeLog> TimeLogs { get; }
    DbSet<TechnicianAvailability> TechnicianAvailabilities { get; }

    Task<int> SaveChangesAsync(CancellationToken cancellationToken = default);
}
