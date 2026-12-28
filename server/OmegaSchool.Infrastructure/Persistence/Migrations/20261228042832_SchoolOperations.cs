using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace OmegaSchool.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class SchoolOperations : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Legacy flags represented a balance check only.
            migrationBuilder.Sql("""UPDATE system.backup_runs SET "IsVerified" = false, "VerifiedAtUtc" = NULL WHERE "IsVerified";""");
            migrationBuilder.AddColumn<int>(
                name: "AccessVersion",
                schema: "identity",
                table: "users",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<bool>(
                name: "CanChat",
                schema: "students",
                table: "student_guardians",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<Guid>(
                name: "EmployeeId",
                schema: "staff",
                table: "salary_components",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "ReceivedQuantity",
                schema: "inventory",
                table: "purchase_requests",
                type: "numeric",
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.Sql("""UPDATE inventory.purchase_requests SET "ReceivedQuantity" = "RequestedQuantity" WHERE "Status" = 3;""");
            migrationBuilder.AddColumn<string>(
                name: "SupplierInvoice",
                schema: "inventory",
                table: "purchase_requests",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "NextAttempt",
                schema: "messages",
                table: "messages",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "NoticeId",
                schema: "messages",
                table: "messages",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "RemovedAt",
                table: "ChatMessages",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "ReplyTo",
                table: "ChatMessages",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "Reported",
                table: "ChatMessages",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateTable(
                name: "ChatPolicies",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    SectionId = table.Column<Guid>(type: "uuid", nullable: false),
                    AnnouncementsOnly = table.Column<bool>(type: "boolean", nullable: false),
                    RetentionDays = table.Column<int>(type: "integer", nullable: true),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    RowVersion = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ChatPolicies", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "ChatReads",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Room = table.Column<string>(type: "text", nullable: false),
                    UserId = table.Column<Guid>(type: "uuid", nullable: false),
                    SeenThrough = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    RowVersion = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ChatReads", x => x.Id);
                });

            migrationBuilder.CreateIndex(
                name: "IX_ChatPolicies_SchoolId_SectionId",
                table: "ChatPolicies",
                columns: new[] { "SchoolId", "SectionId" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_ChatReads_SchoolId_Room_UserId",
                table: "ChatReads",
                columns: new[] { "SchoolId", "Room", "UserId" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "ChatPolicies");

            migrationBuilder.DropTable(
                name: "ChatReads");

            migrationBuilder.DropColumn(
                name: "AccessVersion",
                schema: "identity",
                table: "users");

            migrationBuilder.DropColumn(
                name: "CanChat",
                schema: "students",
                table: "student_guardians");

            migrationBuilder.DropColumn(
                name: "EmployeeId",
                schema: "staff",
                table: "salary_components");

            migrationBuilder.DropColumn(
                name: "ReceivedQuantity",
                schema: "inventory",
                table: "purchase_requests");

            migrationBuilder.DropColumn(
                name: "SupplierInvoice",
                schema: "inventory",
                table: "purchase_requests");

            migrationBuilder.DropColumn(
                name: "NextAttempt",
                schema: "messages",
                table: "messages");

            migrationBuilder.DropColumn(
                name: "NoticeId",
                schema: "messages",
                table: "messages");

            migrationBuilder.DropColumn(
                name: "RemovedAt",
                table: "ChatMessages");

            migrationBuilder.DropColumn(
                name: "ReplyTo",
                table: "ChatMessages");

            migrationBuilder.DropColumn(
                name: "Reported",
                table: "ChatMessages");
        }
    }
}
