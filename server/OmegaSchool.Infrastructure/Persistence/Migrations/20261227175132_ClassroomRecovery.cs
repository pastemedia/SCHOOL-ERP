using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace OmegaSchool.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ClassroomRecovery : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "Expires",
                schema: "lms",
                table: "classroom_displays",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Model",
                schema: "lms",
                table: "classroom_displays",
                type: "text",
                nullable: false,
                defaultValue: "");

            migrationBuilder.AddColumn<Guid>(
                name: "SectionId",
                schema: "lms",
                table: "classroom_displays",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ServiceNotes",
                schema: "lms",
                table: "classroom_displays",
                type: "text",
                nullable: false,
                defaultValue: "");

            migrationBuilder.AddColumn<bool>(
                name: "Archived",
                schema: "lms",
                table: "board_files",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateTable(
                name: "board_revisions",
                schema: "lms",
                columns: table => new
                {
                    FileId = table.Column<Guid>(type: "uuid", nullable: false),
                    Revision = table.Column<int>(type: "integer", nullable: false),
                    Title = table.Column<string>(type: "text", nullable: false),
                    Pages = table.Column<string>(type: "text", nullable: false),
                    Updated = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_board_revisions", x => new { x.FileId, x.Revision });
                    table.ForeignKey(
                        name: "FK_board_revisions_board_files_FileId",
                        column: x => x.FileId,
                        principalSchema: "lms",
                        principalTable: "board_files",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "board_revisions",
                schema: "lms");

            migrationBuilder.DropColumn(
                name: "Expires",
                schema: "lms",
                table: "classroom_displays");

            migrationBuilder.DropColumn(
                name: "Model",
                schema: "lms",
                table: "classroom_displays");

            migrationBuilder.DropColumn(
                name: "SectionId",
                schema: "lms",
                table: "classroom_displays");

            migrationBuilder.DropColumn(
                name: "ServiceNotes",
                schema: "lms",
                table: "classroom_displays");

            migrationBuilder.DropColumn(
                name: "Archived",
                schema: "lms",
                table: "board_files");
        }
    }
}
