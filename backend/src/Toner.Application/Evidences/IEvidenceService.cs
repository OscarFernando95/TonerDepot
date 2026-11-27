using Toner.Application.Evidences.Dtos;
using Toner.Domain.Enums;

namespace Toner.Application.Evidences;

public sealed record EvidenceContent(Stream Content, string ContentType, string FileName);

public interface IEvidenceService
{
    // Sube la foto (o la firma) de un técnico para el ticket u orden que tiene asignados, o la firma de la instalación que
    // tiene en curso (assetId, solo kind Firma). Exactamente uno de los tres ids. La firma exige nombre y cargo de quien firma.
    Task<EvidenceDto> UploadAsync(
        Guid technicianId, EvidenceKind kind, Guid? serviceTicketId, Guid? maintenanceOrderId, Guid? assetId, Stream content,
        string? signerName = null, string? signerRole = null, CancellationToken cancellationToken = default);

    // requesterTechnicianId null = staff (ve todo); un técnico solo ve lo suyo o lo de sus asignaciones.
    Task<IReadOnlyList<EvidenceDto>> ListAsync(
        Guid? serviceTicketId, Guid? maintenanceOrderId, Guid? assetId, Guid? requesterTechnicianId, CancellationToken cancellationToken = default);

    Task<EvidenceContent> GetContentAsync(Guid evidenceId, Guid? requesterTechnicianId, CancellationToken cancellationToken = default);
}
