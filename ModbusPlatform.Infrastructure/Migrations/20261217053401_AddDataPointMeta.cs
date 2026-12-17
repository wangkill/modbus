using Microsoft.EntityFrameworkCore.Migrations;

namespace ModbusPlatform.Infrastructure.Migrations
{
    public partial class AddDataPointMeta : Migration
    {
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "BitOffset",
                table: "ModbusDataPoints",
                type: "INTEGER",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<string>(
                name: "Remark",
                table: "ModbusDataPoints",
                type: "TEXT",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "UnitName",
                table: "ModbusDataPoints",
                type: "TEXT",
                maxLength: 50,
                nullable: true);
        }

        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "BitOffset",
                table: "ModbusDataPoints");

            migrationBuilder.DropColumn(
                name: "Remark",
                table: "ModbusDataPoints");

            migrationBuilder.DropColumn(
                name: "UnitName",
                table: "ModbusDataPoints");
        }
    }
}
