using Microsoft.EntityFrameworkCore.Migrations;

namespace ModbusPlatform.Infrastructure.Migrations
{
    public partial class AddModbusCategory : Migration
    {
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "Category",
                table: "ModbusServices",
                type: "TEXT",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Category",
                table: "ModbusDataPoints",
                type: "TEXT",
                maxLength: 100,
                nullable: true);
        }

        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "Category",
                table: "ModbusServices");

            migrationBuilder.DropColumn(
                name: "Category",
                table: "ModbusDataPoints");
        }
    }
}
