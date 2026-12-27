using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace OmegaSchool.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Smartboards : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "board_files",
                schema: "lms",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    OwnerId = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "text", nullable: false),
                    Pages = table.Column<string>(type: "text", nullable: false),
                    Revision = table.Column<int>(type: "integer", nullable: false),
                    Updated = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_board_files", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "classroom_displays",
                schema: "lms",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    SchoolId = table.Column<Guid>(type: "uuid", nullable: false),
                    Room = table.Column<string>(type: "text", nullable: false),
                    Asset = table.Column<string>(type: "text", nullable: false),
                    TokenHash = table.Column<string>(type: "text", nullable: false),
                    Blanked = table.Column<bool>(type: "boolean", nullable: false),
                    Maintenance = table.Column<bool>(type: "boolean", nullable: false),
                    Version = table.Column<Guid>(type: "uuid", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_classroom_displays", x => x.Id);
                });

            migrationBuilder.CreateIndex(
                name: "IX_board_files_SchoolId_OwnerId_Updated",
                schema: "lms",
                table: "board_files",
                columns: new[] { "SchoolId", "OwnerId", "Updated" });

            migrationBuilder.CreateIndex(
                name: "IX_classroom_displays_SchoolId_Asset",
                schema: "lms",
                table: "classroom_displays",
                columns: new[] { "SchoolId", "Asset" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_classroom_displays_TokenHash",
                schema: "lms",
                table: "classroom_displays",
                column: "TokenHash",
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "board_files",
                schema: "lms");

            migrationBuilder.DropTable(
                name: "classroom_displays",
                schema: "lms");
        }
    }
}
