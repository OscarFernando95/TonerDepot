using FluentValidation;
using Toner.Application.Common.Paging;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Toner.Api.Auth;
using Toner.Application.Clients;
using Toner.Application.Clients.Dtos;
using Toner.Application.Common.Exceptions;
using Toner.Domain.Common;

namespace Toner.Api.Controllers;

[ApiController]
[Route("api/clients")]
// Sin [Authorize(Roles=)] a nivel de clase a propósito: ASP.NET Core combina los roles de clase y de método con AND, así que un
// Cliente nunca podría llegar a GetById. Cada acción declara su conjunto completo de roles (ver ServiceTicketsController).
[Authorize]
public class ClientsController : ControllerBase
{
    private readonly IClientService _clientService;
    private readonly IValidator<CreateClientRequest> _createValidator;
    private readonly IValidator<UpdateClientRequest> _updateValidator;

    public ClientsController(
        IClientService clientService,
        IValidator<CreateClientRequest> createValidator,
        IValidator<UpdateClientRequest> updateValidator)
    {
        _clientService = clientService;
        _createValidator = createValidator;
        _updateValidator = updateValidator;
    }

    [HttpGet]
    [Authorize(Roles = RoleNames.StaffRoles)]
    public async Task<ActionResult<PagedResult<ClientDto>>> List([FromQuery] int? page, [FromQuery] int? pageSize, CancellationToken cancellationToken)
    {
        return Ok(await _clientService.ListAsync(page, pageSize, cancellationToken));
    }

    // Staff lee cualquier cliente; un usuario Cliente solo su propia empresa (la web lo pide al abrir "Nuevo ticket" para saber si
    // es cliente con contrato). RLS ya oculta las demás, pero el chequeo explícito da un 403 claro en vez de un 404 engañoso.
    [HttpGet("{id:guid}")]
    [Authorize(Roles = RoleNames.StaffAndClientRoles)]
    public async Task<ActionResult<ClientDto>> GetById(Guid id, CancellationToken cancellationToken)
    {
        var requestingUser = User.ToRequestingUser();
        if (requestingUser.IsClient && requestingUser.RequireClientId() != id)
        {
            throw new ForbiddenException("Solo puedes consultar la empresa a la que perteneces.");
        }

        return Ok(await _clientService.GetByIdAsync(id, cancellationToken));
    }

    [HttpPost]
    [Authorize(Roles = RoleNames.StaffRoles)]
    public async Task<ActionResult<ClientDto>> Create([FromBody] CreateClientRequest request, CancellationToken cancellationToken)
    {
        await _createValidator.ValidateAndThrowAsync(request, cancellationToken);

        var client = await _clientService.CreateAsync(request, cancellationToken);
        return CreatedAtAction(nameof(GetById), new { id = client.Id }, client);
    }

    [HttpPut("{id:guid}")]
    [Authorize(Roles = RoleNames.StaffRoles)]
    public async Task<ActionResult<ClientDto>> Update(Guid id, [FromBody] UpdateClientRequest request, CancellationToken cancellationToken)
    {
        await _updateValidator.ValidateAndThrowAsync(request, cancellationToken);

        return Ok(await _clientService.UpdateAsync(id, request, cancellationToken));
    }

    [HttpPatch("{id:guid}/status")]
    [Authorize(Roles = RoleNames.StaffRoles)]
    public async Task<ActionResult<ClientDto>> SetStatus(Guid id, [FromBody] SetActiveStatusRequest request, CancellationToken cancellationToken)
    {
        return Ok(await _clientService.SetActiveStatusAsync(id, request.IsActive, cancellationToken));
    }
}
