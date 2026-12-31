namespace Toner.Application.Tickets.Dtos;

public class RequiredPartInput
{
    public Guid ItemId { get; set; }
    public int Quantity { get; set; } = 1;
}

public class SetRequiredPartsRequest
{
    public List<RequiredPartInput> Parts { get; set; } = new();
}

public class TicketRequiredPartDto
{
    public Guid ItemId { get; set; }
    public string ItemName { get; set; } = string.Empty;
    public int Quantity { get; set; }
}
