using System;
using System.Linq;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Persistence
{
    public static class DbInitializer
    {
        public static void Initialize(AppDbContext db)
        {
            db.Database.Migrate();

            if (!db.AppUsers.Any() && !db.AppRoles.Any() && !db.AppMenus.Any())
            {
                SeedRbac(db);
            }

            if (!db.ModbusServices.Any())
            {
                SeedModbusDemo(db);
            }

            EmsModbusSeeder.Seed(db);
        }

        private static void SeedRbac(AppDbContext db)
        {
            var dashboard = new AppMenu { Name = "首页", Icon = "dashboard", Path = "/", SortOrder = 1, Visible = true };
            var services = new AppMenu { Name = "服务管理", Icon = "api", Path = "/services", SortOrder = 2, Visible = true };
            var monitor = new AppMenu { Name = "实时监控", Icon = "monitor", Path = "/monitor", SortOrder = 3, Visible = true };
            var system = new AppMenu { Name = "系统管理", Icon = "setting", Path = "/system", SortOrder = 4, Visible = true };

            db.AppMenus.AddRange(dashboard, services, monitor, system);
            db.SaveChanges();

            var users = new AppMenu { Name = "用户管理", Icon = "user", Path = "/sys/users", SortOrder = 1, ParentId = system.Id, Visible = true };
            var roles = new AppMenu { Name = "角色管理", Icon = "team", Path = "/sys/roles", SortOrder = 2, ParentId = system.Id, Visible = true };
            var menus = new AppMenu { Name = "菜单管理", Icon = "menu", Path = "/sys/menus", SortOrder = 3, ParentId = system.Id, Visible = true };

            db.AppMenus.AddRange(users, roles, menus);
            db.SaveChanges();

            var adminRole = new AppRole { Name = "Administrator", Description = "系统管理员" };
            db.AppRoles.Add(adminRole);
            db.SaveChanges();

            foreach (var menu in db.AppMenus.ToList())
                db.RoleMenus.Add(new RoleMenu { RoleId = adminRole.Id, MenuId = menu.Id });
            db.SaveChanges();

            var hasher = new PasswordHasher<AppUser>();
            var admin = new AppUser
            {
                UserName = "admin",
                DisplayName = "管理员",
                Enabled = true
            };
            admin.PasswordHash = hasher.HashPassword(admin, "Admin@123");

            db.AppUsers.Add(admin);
            db.SaveChanges();

            db.UserRoles.Add(new UserRole { UserId = admin.Id, RoleId = adminRole.Id });
            db.SaveChanges();

            System.Console.WriteLine("[DbInitializer] RBAC 初始数据已写入 SQLite：admin / Admin@123");
        }

        private static void SeedModbusDemo(AppDbContext db)
        {
            var service = new ModbusService
            {
                Name = "Demo-Server-TCP",
                Category = "模拟服务",
                Description = "Auto-created demo Modbus TCP server",
                Role = ModbusRole.Server,
                TransportType = ModbusTransportType.Tcp,
                Host = "127.0.0.1",
                Port = 5020,
                UnitId = 1,
                Enabled = true
            };

            var serverPoint = new ModbusDataPoint
            {
                Name = "HR-100",
                Category = "状态数据",
                RegisterType = ModbusRegisterType.HoldingRegister,
                Address = 100,
                Length = 1,
                DataType = ModbusDataType.UInt16,
                Scale = 1,
                Offset = 0,
                ReadOnly = false
            };

            serverPoint.Service = service;
            service.DataPoints.Add(serverPoint);
            db.ModbusServices.Add(service);

            var master = new ModbusService
            {
                Name = "Demo-Master-TCP",
                Category = "模拟服务",
                Description = "Auto-created demo Modbus TCP master",
                Role = ModbusRole.Master,
                TransportType = ModbusTransportType.Tcp,
                Host = "127.0.0.1",
                Port = 5020,
                UnitId = 1,
                PollingIntervalMs = 1000,
                Enabled = true
            };

            var masterPoint = new ModbusDataPoint
            {
                Name = "Master-HR-100",
                Category = "状态数据",
                RegisterType = ModbusRegisterType.HoldingRegister,
                Address = 100,
                Length = 1,
                DataType = ModbusDataType.UInt16,
                Scale = 1,
                Offset = 0,
                ReadOnly = true
            };

            masterPoint.Service = master;
            master.DataPoints.Add(masterPoint);
            db.ModbusServices.Add(master);
            db.SaveChanges();

            System.Console.WriteLine("[DbInitializer] Demo Modbus 服务已写入 SQLite");
        }
    }
}
