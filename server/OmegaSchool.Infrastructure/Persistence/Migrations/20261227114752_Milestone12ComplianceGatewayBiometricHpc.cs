using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace OmegaSchool.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Milestone12ComplianceGatewayBiometricHpc : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "biometric_devices",
                schema: "attendance",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    DeviceCode = table.Column<string>(type: "text", nullable: false),
                    Name = table.Column<string>(type: "text", nullable: false),
                    Vendor = table.Column<string>(type: "text", nullable: false),
                    Location = table.Column<string>(type: "text", nullable: true),
                    LateCutoffTime = table.Column<TimeOnly>(type: "time without time zone", nullable: false),
                    DefaultSessionSlot = table.Column<string>(type: "text", nullable: false),
                    EncryptedWebhookSecret = table.Column<string>(type: "text", nullable: true),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    RowVersion = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_biometric_devices", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "biometric_import_logs",
                schema: "attendance",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    SourceType = table.Column<string>(type: "text", nullable: false),
                    DeviceCode = table.Column<string>(type: "text", nullable: false),
                    TotalPunches = table.Column<int>(type: "integer", nullable: false),
                    MatchedStudents = table.Column<int>(type: "integer", nullable: false),
                    UnmatchedIdentifiers = table.Column<int>(type: "integer", nullable: false),
                    SessionsUpdated = table.Column<int>(type: "integer", nullable: false),
                    SkippedLockedSessions = table.Column<int>(type: "integer", nullable: false),
                    ErrorsJson = table.Column<string>(type: "text", nullable: true),
                    ImportedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    RowVersion = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_biometric_import_logs", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "online_payment_orders",
                schema: "fees",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    StudentId = table.Column<Guid>(type: "uuid", nullable: false),
                    InvoiceId = table.Column<Guid>(type: "uuid", nullable: false),
                    Provider = table.Column<string>(type: "text", nullable: false),
                    OrderNumber = table.Column<string>(type: "text", nullable: false),
                    ProviderOrderId = table.Column<string>(type: "text", nullable: true),
                    ProviderPaymentId = table.Column<string>(type: "text", nullable: true),
                    Amount = table.Column<decimal>(type: "numeric(18,2)", precision: 18, scale: 2, nullable: false),
                    Currency = table.Column<string>(type: "text", nullable: false),
                    Status = table.Column<int>(type: "integer", nullable: false),
                    UpiIntentUri = table.Column<string>(type: "text", nullable: true),
                    PaymentId = table.Column<Guid>(type: "uuid", nullable: true),
                    ReceiptId = table.Column<Guid>(type: "uuid", nullable: true),
                    RawEventId = table.Column<string>(type: "text", nullable: true),
                    ReconciledAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    FailureReason = table.Column<string>(type: "text", nullable: true),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    RowVersion = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_online_payment_orders", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "payment_gateway_configs",
                schema: "fees",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Provider = table.Column<string>(type: "text", nullable: false),
                    MerchantId = table.Column<string>(type: "text", nullable: true),
                    UpiVpa = table.Column<string>(type: "text", nullable: true),
                    PayeeName = table.Column<string>(type: "text", nullable: true),
                    EncryptedApiSecret = table.Column<string>(type: "text", nullable: true),
                    EncryptedWebhookSecret = table.Column<string>(type: "text", nullable: true),
                    IsEnabled = table.Column<bool>(type: "boolean", nullable: false),
                    IsLiveMode = table.Column<bool>(type: "boolean", nullable: false),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    CreatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAtUtc = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    RowVersion = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_payment_gateway_configs", x => x.Id);
                });

            migrationBuilder.CreateIndex(
                name: "IX_biometric_devices_SchoolId_DeviceCode",
                schema: "attendance",
                table: "biometric_devices",
                columns: new[] { "SchoolId", "DeviceCode" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_biometric_import_logs_SchoolId_ImportedAtUtc",
                schema: "attendance",
                table: "biometric_import_logs",
                columns: new[] { "SchoolId", "ImportedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_online_payment_orders_SchoolId_OrderNumber",
                schema: "fees",
                table: "online_payment_orders",
                columns: new[] { "SchoolId", "OrderNumber" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_online_payment_orders_SchoolId_ProviderOrderId",
                schema: "fees",
                table: "online_payment_orders",
                columns: new[] { "SchoolId", "ProviderOrderId" });

            migrationBuilder.CreateIndex(
                name: "IX_payment_gateway_configs_SchoolId_Provider",
                schema: "fees",
                table: "payment_gateway_configs",
                columns: new[] { "SchoolId", "Provider" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "biometric_devices",
                schema: "attendance");

            migrationBuilder.DropTable(
                name: "biometric_import_logs",
                schema: "attendance");

            migrationBuilder.DropTable(
                name: "online_payment_orders",
                schema: "fees");

            migrationBuilder.DropTable(
                name: "payment_gateway_configs",
                schema: "fees");
        }
    }
}
