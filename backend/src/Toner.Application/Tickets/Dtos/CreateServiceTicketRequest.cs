namespace Toner.Application.Tickets.Dtos;

public class CreateServiceTicketRequest
{
    public Guid ClientLocationId { get; set; }
    public Guid? AssetId { get; set; }
    public string Description { get; set; } = string.Empty;

    // Nombre del enum Toner.Domain.Enums.ServiceTicketPriority. Si se omite, se asume Media.
    public string? Priority { get; set; }

    // Piezas que el técnico debe registrar para poder resolver el ticket. Solo las define el personal.
    public List<RequiredPartInput> RequiredParts { get; set; } = new();
}
