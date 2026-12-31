using Toner.Application.Contracts;
using FluentValidation;
using FluentValidation.Results;
using Toner.Application.Geo;
using Toner.Application.Inventory;
using Toner.Application.Evidences;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.Logging;
using Microsoft.EntityFrameworkCore;
using Toner.Application.Assets;
using Toner.Application.Assets.Dtos;
using Toner.Application.Assignment;
using Toner.Application.Calendar;
using Toner.Application.Common;
using Toner.Application.Common.Paging;
using Toner.Application.Common.Exceptions;
using Toner.Application.Common.Interfaces;
using Toner.Application.Maintenance;
using Toner.Application.Maintenance.Dtos;
using Toner.Application.Technicians.Dtos;
using Toner.Application.Tickets;
using Toner.Domain.Common;
using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Technicians;

// Consultas y validaciones compartidas por el check-in y el check-out.
public partial class TechnicianCheckInService
{
    // El ClientId denormalizado de las tablas de fase 3b se captura al escribir. En este servicio el
    // origen es siempre el activo, del que solo se tiene el id — de ahí esta consulta puntual por PK.
    // Devuelve null si el activo está en bodega: esa fila no pertenece a ningún cliente y la política
    // RLS no se la muestra a nadie (fail-closed).
    // Coordenadas de la sede de la visita: la del ticket, o la sede actual del activo (órdenes e instalaciones).
    private async Task<(double? Latitude, double? Longitude)> GetSiteCoordinatesAsync(
        Guid? serviceTicketId, Guid? maintenanceOrderId, Guid? assetId, CancellationToken cancellationToken)
    {
        if (serviceTicketId.HasValue)
        {
            var site = await _db.ServiceTickets.Where(t => t.Id == serviceTicketId.Value)
                .Select(t => new { t.ClientLocation.Latitude, t.ClientLocation.Longitude }).FirstOrDefaultAsync(cancellationToken);
            return (site?.Latitude, site?.Longitude);
        }

        var resolvedAssetId = assetId;
        if (maintenanceOrderId.HasValue)
        {
            resolvedAssetId = await _db.MaintenanceOrders.Where(o => o.Id == maintenanceOrderId.Value)
                .Select(o => (Guid?)o.AssetId).FirstOrDefaultAsync(cancellationToken);
        }

        if (!resolvedAssetId.HasValue)
        {
            return (null, null);
        }

        var assetSite = await _db.Assets.Where(a => a.Id == resolvedAssetId.Value && a.CurrentClientLocation != null)
            .Select(a => new { a.CurrentClientLocation!.Latitude, a.CurrentClientLocation.Longitude }).FirstOrDefaultAsync(cancellationToken);
        return (assetSite?.Latitude, assetSite?.Longitude);
    }

    // La evidencia (foto o firma) debe existir, ser de este técnico, del tipo esperado, del mismo ticket/orden y no estar ya
    // atada a otro check-in/out (no se reutiliza). `action`/`retake` ajustan el texto de los errores (tomar la foto / recoger la firma).
    private async Task<Evidence> RequireEvidenceAsync(
        Guid? evidenceId, EvidenceKind kind, Guid? serviceTicketId, Guid? maintenanceOrderId, Guid uploaderUserId,
        string description, string property, CancellationToken cancellationToken,
        string action = "tomar", string retake = "Vuelve a tomarla.", Guid? assetId = null)
    {
        if (!evidenceId.HasValue)
        {
            throw InvalidInput(property, $"Debes {action} {description} antes de continuar.");
        }

        var evidence = await _db.Evidences.FirstOrDefaultAsync(e => e.Id == evidenceId.Value, cancellationToken)
            ?? throw InvalidInput(property, $"No se encontró {description}. {retake}");

        if (evidence.UploadedByUserId != uploaderUserId
            || evidence.Kind != kind
            || evidence.ServiceTicketId != serviceTicketId
            || evidence.MaintenanceOrderId != maintenanceOrderId
            || evidence.AssetId != assetId)
        {
            throw InvalidInput(property, $"La evidencia enviada no corresponde a {description} de esta visita.");
        }

        if (evidence.TimeLogId.HasValue)
        {
            throw new ConflictException("Esa evidencia ya se usó en otra visita. Vuelve a capturarla.");
        }

        return evidence;
    }

    private Task<bool> IsUnderActiveContractAsync(Guid assetId, CancellationToken cancellationToken) =>
        _db.ContractAssets.AnyAsync(
            ca => ca.AssetId == assetId && ca.EndDate == null && ca.Contract.Status == ContractStatus.Activo, cancellationToken);

    private Task<Guid?> GetAssetClientIdAsync(Guid assetId, CancellationToken cancellationToken) =>
        _db.Assets.Where(a => a.Id == assetId).Select(a => a.ClientId).FirstOrDefaultAsync(cancellationToken);

    // La fecha de lectura de un check-out (instalación, orden o ticket) no puede caer fuera de la
    // vigencia del contrato que cubre ese activo — de lo contrario queda un registro que contradice el
    // contrato mismo (ej. una "instalación" fechada antes de que el contrato exista). El caller siempre
    // pasa la fecha EFECTIVA (request.InitialCounterDate ?? DateTime.UtcNow), así que dejar el campo de
    // fecha vacío no evade esta regla. Si el activo no tiene un contrato activo vinculado, no hay nada
    // que validar aquí.
    private async Task EnsureCounterDateWithinContractAsync(Guid assetId, DateTime counterDate, CancellationToken cancellationToken)
    {
        var contractId = await _db.ContractAssets
            .Where(ca => ca.AssetId == assetId && ca.EndDate == null)
            .Select(ca => (Guid?)ca.ContractId)
            .FirstOrDefaultAsync(cancellationToken);
        if (!contractId.HasValue) return;

        var contract = await _db.Contracts.FirstOrDefaultAsync(c => c.Id == contractId.Value, cancellationToken);
        if (contract is null) return;

        if (ContractDateRule.IsOutside(contract, counterDate))
        {
            var rango = contract.EndDate.HasValue
                ? $"entre el {contract.StartDate:dd/MM/yyyy} y el {contract.EndDate.Value:dd/MM/yyyy}"
                : $"a partir del {contract.StartDate:dd/MM/yyyy}";
            throw InvalidInput(nameof(CheckOutRequest.InitialCounterDate), $"La fecha de la lectura debe estar {rango}, según la vigencia del contrato de este cliente.");
        }
    }

    // Entrada del técnico inválida o incompleta (falta un dato, una foto, un contador menor al anterior...): es
    // un 400 con el campo señalado, no un 409. Los 409 quedan para conflictos de ESTADO — visita ya en curso,
    // ticket en otro estado, otro técnico atendiendo, foto ya usada (AUDIT.md H-37).
    private static ValidationException InvalidInput(string property, string message) =>
        new(new[] { new ValidationFailure(property, message) });
}
