using System;
using Microsoft.EntityFrameworkCore.Migrations;

namespace ModbusPlatform.Infrastructure.Migrations
{
    public partial class InitialCreate : Migration
    {
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "ModbusServices",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "TEXT", nullable: false),
                    Name = table.Column<string>(type: "TEXT", maxLength: 200, nullable: false),
                    Description = table.Column<string>(type: "TEXT", maxLength: 1000, nullable: true),
                    Role = table.Column<int>(type: "INTEGER", nullable: false),
                    TransportType = table.Column<int>(type: "INTEGER", nullable: false),
                    Enabled = table.Column<bool>(type: "INTEGER", nullable: false),
                    Host = table.Column<string>(type: "TEXT", maxLength: 200, nullable: true),
                    Port = table.Column<int>(type: "INTEGER", nullable: true),
                    SerialPortName = table.Column<string>(type: "TEXT", maxLength: 50, nullable: true),
                    BaudRate = table.Column<int>(type: "INTEGER", nullable: true),
                    Parity = table.Column<int>(type: "INTEGER", nullable: true),
                    DataBits = table.Column<int>(type: "INTEGER", nullable: true),
                    StopBits = table.Column<int>(type: "INTEGER", nullable: true),
                    ReadTimeoutMs = table.Column<int>(type: "INTEGER", nullable: true),
                    UnitId = table.Column<byte>(type: "INTEGER", nullable: false),
                    PollingIntervalMs = table.Column<int>(type: "INTEGER", nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "TEXT", nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "TEXT", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ModbusServices", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "ModbusUnits",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "TEXT", nullable: false),
                    ServiceId = table.Column<Guid>(type: "TEXT", nullable: false),
                    UnitId = table.Column<byte>(type: "INTEGER", nullable: false),
                    Description = table.Column<string>(type: "TEXT", maxLength: 500, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ModbusUnits", x => x.Id);
                    table.ForeignKey(
                        name: "FK_ModbusUnits_ModbusServices_ServiceId",
                        column: x => x.ServiceId,
                        principalTable: "ModbusServices",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "ModbusDataPoints",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "TEXT", nullable: false),
                    ServiceId = table.Column<Guid>(type: "TEXT", nullable: false),
                    ModbusUnitId = table.Column<Guid>(type: "TEXT", nullable: true),
                    Name = table.Column<string>(type: "TEXT", maxLength: 200, nullable: false),
                    Description = table.Column<string>(type: "TEXT", maxLength: 1000, nullable: true),
                    RegisterType = table.Column<int>(type: "INTEGER", nullable: false),
                    Address = table.Column<ushort>(type: "INTEGER", nullable: false),
                    Length = table.Column<ushort>(type: "INTEGER", nullable: false),
                    DataType = table.Column<int>(type: "INTEGER", nullable: false),
                    ByteOrder = table.Column<int>(type: "INTEGER", nullable: false),
                    Scale = table.Column<double>(type: "REAL", nullable: false),
                    Offset = table.Column<double>(type: "REAL", nullable: false),
                    ReadOnly = table.Column<bool>(type: "INTEGER", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ModbusDataPoints", x => x.Id);
                    table.ForeignKey(
                        name: "FK_ModbusDataPoints_ModbusServices_ServiceId",
                        column: x => x.ServiceId,
                        principalTable: "ModbusServices",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_ModbusDataPoints_ModbusUnits_ModbusUnitId",
                        column: x => x.ModbusUnitId,
                        principalTable: "ModbusUnits",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_ModbusDataPoints_ModbusUnitId",
                table: "ModbusDataPoints",
                column: "ModbusUnitId");

            migrationBuilder.CreateIndex(
                name: "IX_ModbusDataPoints_ServiceId_Name",
                table: "ModbusDataPoints",
                columns: new[] { "ServiceId", "Name" });

            migrationBuilder.CreateIndex(
                name: "IX_ModbusServices_Name",
                table: "ModbusServices",
                column: "Name");

            migrationBuilder.CreateIndex(
                name: "IX_ModbusUnits_ServiceId_UnitId",
                table: "ModbusUnits",
                columns: new[] { "ServiceId", "UnitId" },
                unique: true);
        }

        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "ModbusDataPoints");

            migrationBuilder.DropTable(
                name: "ModbusUnits");

            migrationBuilder.DropTable(
                name: "ModbusServices");
        }
    }
}
