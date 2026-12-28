using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace OmegaSchool.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class RefundEvidence : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "ProviderRefundId",
                schema: "fees",
                table: "refunds",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ProviderState",
                schema: "fees",
                table: "refunds",
                type: "text",
                nullable: false,
                defaultValue: "Legacy");

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "ProviderUpdatedAtUtc",
                schema: "fees",
                table: "refunds",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_refunds_SchoolId_ProviderRefundId",
                schema: "fees",
                table: "refunds",
                columns: new[] { "SchoolId", "ProviderRefundId" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_refunds_SchoolId_ProviderRefundId",
                schema: "fees",
                table: "refunds");

            migrationBuilder.DropColumn(
                name: "ProviderRefundId",
                schema: "fees",
                table: "refunds");

            migrationBuilder.DropColumn(
                name: "ProviderState",
                schema: "fees",
                table: "refunds");

            migrationBuilder.DropColumn(
                name: "ProviderUpdatedAtUtc",
                schema: "fees",
                table: "refunds");
        }
    }
}
