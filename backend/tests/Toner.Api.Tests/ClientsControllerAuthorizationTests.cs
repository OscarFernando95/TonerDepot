using System.Security.Claims;
using FluentValidation;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Toner.Api.Controllers;
using Toner.Application.Clients;
using Toner.Application.Clients.Dtos;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Paging;
using Toner.Domain.Common;

namespace Toner.Api.Tests;

// La web de un usuario Cliente lee su propia empresa al abrir "Nuevo ticket" (GET /api/clients/{id}). Antes el controlador era
// solo para staff y el diálogo nunca abría. Ahora el Cliente lee SU empresa y ninguna otra.
public class ClientsControllerAuthorizationTests
{
    private static ClientsController BuildController(string role, string? clientId, out FakeClientService service)
    {
        service = new FakeClientService();
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, Guid.NewGuid().ToString()),
            new(ClaimTypes.Role, role)
        };
        if (clientId is not null)
        {
            claims.Add(new Claim("client_id", clientId));
        }

        return new ClientsController(service, null!, null!)
        {
            ControllerContext = new ControllerContext
            {
                HttpContext = new DefaultHttpContext { User = new ClaimsPrincipal(new ClaimsIdentity(claims, "test")) }
            }
        };
    }

    [Fact]
    public async Task GetById_ClienteDeSuPropiaEmpresa_Pasa()
    {
        var clientId = Guid.NewGuid();
        var controller = BuildController(RoleNames.Cliente, clientId.ToString(), out var service);

        var result = await controller.GetById(clientId, CancellationToken.None);

        Assert.IsType<OkObjectResult>(result.Result);
        Assert.Equal(1, service.Calls);
    }

    [Fact]
    public async Task GetById_ClienteDeOtraEmpresa_LanzaForbidden_YNoConsultaNada()
    {
        var controller = BuildController(RoleNames.Cliente, Guid.NewGuid().ToString(), out var service);

        await Assert.ThrowsAsync<ForbiddenException>(() => controller.GetById(Guid.NewGuid(), CancellationToken.None));

        Assert.Equal(0, service.Calls);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("no-es-un-guid")]
    public async Task GetById_ClienteSinClaimClientIdValido_LanzaForbidden_NoUn500(string? clientIdClaim)
    {
        var controller = BuildController(RoleNames.Cliente, clientIdClaim, out var service);

        await Assert.ThrowsAsync<ForbiddenException>(() => controller.GetById(Guid.NewGuid(), CancellationToken.None));

        Assert.Equal(0, service.Calls);
    }

    [Theory]
    [InlineData(RoleNames.Administrador)]
    [InlineData(RoleNames.Coordinador)]
    public async Task GetById_Staff_LeeCualquierCliente(string role)
    {
        var controller = BuildController(role, clientId: null, out var service);

        await controller.GetById(Guid.NewGuid(), CancellationToken.None);

        Assert.Equal(1, service.Calls);
    }

    private sealed class FakeClientService : IClientService
    {
        public int Calls { get; private set; }

        public Task<ClientDto> GetByIdAsync(Guid id, CancellationToken cancellationToken = default)
        {
            Calls++;
            return Task.FromResult(new ClientDto { Id = id, Name = "Cliente de prueba" });
        }

        public Task<ClientDto> CreateAsync(CreateClientRequest request, CancellationToken cancellationToken = default) => throw new NotSupportedException();
        public Task<PagedResult<ClientDto>> ListAsync(int? page, int? pageSize, CancellationToken cancellationToken = default) => throw new NotSupportedException();
        public Task<ClientDto> UpdateAsync(Guid id, UpdateClientRequest request, CancellationToken cancellationToken = default) => throw new NotSupportedException();
        public Task<ClientDto> SetActiveStatusAsync(Guid id, bool isActive, CancellationToken cancellationToken = default) => throw new NotSupportedException();
    }
}
