using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Toner.Domain.Entities;

namespace Toner.Infrastructure.Persistence.Configurations;

public class TicketRequiredPartConfiguration : IEntityTypeConfiguration<TicketRequiredPart>
{
    public void Configure(EntityTypeBuilder<TicketRequiredPart> builder)
    {
        builder.ConfigureBaseEntity();
        builder.ToTable("TicketRequiredParts");

        builder.HasIndex(p => new { p.ServiceTicketId, p.InventoryItemId }).IsUnique();
        // Índice del predicado de la política RLS (sargable).
        builder.HasIndex(p => p.ClientId);

        builder.HasOne(p => p.ServiceTicket)
            .WithMany(t => t.RequiredParts)
            .HasForeignKey(p => p.ServiceTicketId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(p => p.InventoryItem)
            .WithMany()
            .HasForeignKey(p => p.InventoryItemId)
            .OnDelete(DeleteBehavior.Restrict);
    }
}
