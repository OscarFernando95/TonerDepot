using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Toner.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddTicketRequiredParts : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "TicketRequiredParts",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ServiceTicketId = table.Column<Guid>(type: "uuid", nullable: false),
                    ClientId = table.Column<Guid>(type: "uuid", nullable: false),
                    InventoryItemId = table.Column<Guid>(type: "uuid", nullable: false),
                    Quantity = table.Column<int>(type: "integer", nullable: false),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_TicketRequiredParts", x => x.Id);
                    table.ForeignKey(
                        name: "FK_TicketRequiredParts_InventoryItems_InventoryItemId",
                        column: x => x.InventoryItemId,
                        principalTable: "InventoryItems",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_TicketRequiredParts_ServiceTickets_ServiceTicketId",
                        column: x => x.ServiceTicketId,
                        principalTable: "ServiceTickets",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_TicketRequiredParts_ClientId",
                table: "TicketRequiredParts",
                column: "ClientId");

            migrationBuilder.CreateIndex(
                name: "IX_TicketRequiredParts_InventoryItemId",
                table: "TicketRequiredParts",
                column: "InventoryItemId");

            migrationBuilder.CreateIndex(
                name: "IX_TicketRequiredParts_ServiceTicketId_InventoryItemId",
                table: "TicketRequiredParts",
                columns: new[] { "ServiceTicketId", "InventoryItemId" },
                unique: true);

            migrationBuilder.Sql(@"
                DO $$
                BEGIN
                  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'toner_app_staff') THEN
                    RAISE EXCEPTION
                      'Falta el rol toner_app_staff. Corre docker/postgres/create-app-role.sh contra '
                      'esta base antes de aplicar la migración.';
                  END IF;
                END
                $$;

                ALTER TABLE ""TicketRequiredParts"" ENABLE ROW LEVEL SECURITY;
                ALTER TABLE ""TicketRequiredParts"" FORCE ROW LEVEL SECURITY;

                CREATE POLICY ticketrequiredparts_client_isolation ON ""TicketRequiredParts""
                  FOR ALL TO toner_app
                  USING (""ClientId"" = NULLIF(current_setting('app.current_client_id', true), '')::uuid)
                  WITH CHECK (""ClientId"" = NULLIF(current_setting('app.current_client_id', true), '')::uuid);

                CREATE POLICY ticketrequiredparts_staff_access ON ""TicketRequiredParts""
                  FOR ALL TO toner_app_staff
                  USING (true) WITH CHECK (true);
            ");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(@"
                DROP POLICY IF EXISTS ticketrequiredparts_client_isolation ON ""TicketRequiredParts"";
                DROP POLICY IF EXISTS ticketrequiredparts_staff_access ON ""TicketRequiredParts"";
            ");

            migrationBuilder.DropTable(
                name: "TicketRequiredParts");
        }
    }
}
