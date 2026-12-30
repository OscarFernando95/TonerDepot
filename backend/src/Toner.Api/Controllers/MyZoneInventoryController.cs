using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Toner.Api.Auth;
using Toner.Application.Common.Paging;
using Toner.Application.Inventory;
using Toner.Application.Inventory.Dtos;
using Toner.Domain.Common;

namespace Toner.Api.Controllers;

// El inventario de las zonas del técnico, solo lectura. El servicio limita cada consulta a sus bodegas.
[ApiController]
[Route("api/inventory/my-zone")]
[Authorize(Roles = RoleNames.Tecnico)]
public class MyZoneInventoryController : ControllerBase
{
    private readonly IInventoryService _inventory;

    public MyZoneInventoryController(IInventoryService inventory) => _inventory = inventory;

    [HttpGet("locations")]
    public async Task<ActionResult<IReadOnlyList<InventoryLocationDto>>> ListLocations(CancellationToken cancellationToken)
    {
        return Ok(await _inventory.ListMyZoneLocationsAsync(User.ToRequestingUser().UserId, cancellationToken));
    }

    [HttpGet("stock")]
    public async Task<ActionResult<PagedResult<StockRowDto>>> ListStock(
        [FromQuery] Guid? locationId, [FromQuery] string? search, [FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _inventory.ListMyZoneStockAsync(User.ToRequestingUser().UserId, locationId, search, page, pageSize, cancellationToken));
    }

    [HttpGet("movements")]
    public async Task<ActionResult<PagedResult<InventoryMovementDto>>> ListMovements(
        [FromQuery] Guid? locationId, [FromQuery] bool consumption, [FromQuery] string? search, [FromQuery] string? cursor, [FromQuery] int? pageSize,
        CancellationToken cancellationToken)
    {
        return Ok(await _inventory.ListMyZoneMovementsAsync(User.ToRequestingUser().UserId, locationId, consumption, search, cursor, pageSize, cancellationToken));
    }
}
