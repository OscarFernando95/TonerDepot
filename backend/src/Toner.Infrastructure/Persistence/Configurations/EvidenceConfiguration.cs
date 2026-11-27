using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Toner.Domain.Entities;

namespace Toner.Infrastructure.Persistence.Configurations;

public class EvidenceConfiguration : IEntityTypeConfiguration<Evidence>
{
    public void Configure(EntityTypeBuilder<Evidence> builder)
    {
        builder.ConfigureBaseEntity();
        builder.ToTable("Evidences", t => t.HasCheckConstraint(
            "CK_Evidences_ExactlyOneTarget",
            "(CASE WHEN \"ServiceTicketId\" IS NOT NULL THEN 1 ELSE 0 END + " +
            "CASE WHEN \"MaintenanceOrderId\" IS NOT NULL THEN 1 ELSE 0 END + " +
            "CASE WHEN \"AssetId\" IS NOT NULL THEN 1 ELSE 0 END) = 1"));

        builder.Property(e => e.Kind).HasConversion<string>().HasMaxLength(20);
        builder.HasIndex(e => e.ClientId);
        builder.HasIndex(e => e.TimeLogId);
        builder.HasIndex(e => e.AssetId);
        builder.Property(e => e.SignerName).HasMaxLength(150);
        builder.Property(e => e.SignerRole).HasMaxLength(100);

        builder.Property(e => e.FileUrl).IsRequired().HasMaxLength(1000);
        builder.Property(e => e.FileName).IsRequired().HasMaxLength(300);
        builder.Property(e => e.ContentType).IsRequired().HasMaxLength(100);

        builder.HasOne(e => e.ServiceTicket)
            .WithMany(t => t.Evidences)
            .HasForeignKey(e => e.ServiceTicketId)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasOne(e => e.MaintenanceOrder)
            .WithMany(o => o.Evidences)
            .HasForeignKey(e => e.MaintenanceOrderId)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasOne(e => e.Asset)
            .WithMany()
            .HasForeignKey(e => e.AssetId)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasOne(e => e.UploadedByUser)
            .WithMany()
            .HasForeignKey(e => e.UploadedByUserId)
            .OnDelete(DeleteBehavior.Restrict);
    }
}
