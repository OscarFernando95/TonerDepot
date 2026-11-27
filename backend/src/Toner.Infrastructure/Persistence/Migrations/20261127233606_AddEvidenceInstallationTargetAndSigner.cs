using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Toner.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddEvidenceInstallationTargetAndSigner : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(
                name: "CK_Evidences_ExactlyOneTarget",
                table: "Evidences");

            migrationBuilder.AddColumn<Guid>(
                name: "AssetId",
                table: "Evidences",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SignerName",
                table: "Evidences",
                type: "character varying(150)",
                maxLength: 150,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SignerRole",
                table: "Evidences",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_Evidences_AssetId",
                table: "Evidences",
                column: "AssetId");

            migrationBuilder.AddCheckConstraint(
                name: "CK_Evidences_ExactlyOneTarget",
                table: "Evidences",
                sql: "(CASE WHEN \"ServiceTicketId\" IS NOT NULL THEN 1 ELSE 0 END + CASE WHEN \"MaintenanceOrderId\" IS NOT NULL THEN 1 ELSE 0 END + CASE WHEN \"AssetId\" IS NOT NULL THEN 1 ELSE 0 END) = 1");

            migrationBuilder.AddForeignKey(
                name: "FK_Evidences_Assets_AssetId",
                table: "Evidences",
                column: "AssetId",
                principalTable: "Assets",
                principalColumn: "Id",
                onDelete: ReferentialAction.Restrict);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_Evidences_Assets_AssetId",
                table: "Evidences");

            migrationBuilder.DropIndex(
                name: "IX_Evidences_AssetId",
                table: "Evidences");

            migrationBuilder.DropCheckConstraint(
                name: "CK_Evidences_ExactlyOneTarget",
                table: "Evidences");

            migrationBuilder.DropColumn(
                name: "AssetId",
                table: "Evidences");

            migrationBuilder.DropColumn(
                name: "SignerName",
                table: "Evidences");

            migrationBuilder.DropColumn(
                name: "SignerRole",
                table: "Evidences");

            migrationBuilder.AddCheckConstraint(
                name: "CK_Evidences_ExactlyOneTarget",
                table: "Evidences",
                sql: "(\"ServiceTicketId\" IS NOT NULL) <> (\"MaintenanceOrderId\" IS NOT NULL)");
        }
    }
}
