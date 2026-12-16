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
        /// <summary>
        /// 数据库迁移，并仅在数据库为空时写入首次初始化数据。
        /// 后台管理数据（用户/角色/菜单）之后完全由 SQLite 保存，不再由启动代码覆盖。
        /// </summary>
        public static void Initialize(AppDbContext db)
        {
            db.Database.Migrate();

            // 只有用户、角色、菜单三张表都为空时才初始化 RBAC 默认数据
            if (!db.AppUsers.Any() && !db.AppRoles.Any() && !db.AppMenus.Any())
            {
                SeedRbac(db);
            }

            // 只有没有任何 Modbus 服务时才创建演示服务
            if (!db.ModbusServices.Any())
            {
                SeedModbusDemo(db);
            }
        }

        private static void SeedRbac(AppDbContext db)
        {
            // 1. 菜单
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

            // 2. 管理员角色
            var adminRole = new AppRole { Name = "Administrator", Description = "系统管理员" };
            db.AppRoles.Add(adminRole);
            db.SaveChanges();

            // 3. 管理员角色拥有全部菜单
            var allMenus = db.AppMenus.ToList();
            foreach (var menu in allMenus)
            {
                db.RoleMenus.Add(new RoleMenu { RoleId = adminRole.Id, MenuId = menu.Id });
            }
            db.SaveChanges();

            // 4. 默认管理员账号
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

            Console.WriteLine("[DbInitializer] RBAC 初始数据已写入 SQLite：admin / Admin@123");
        }

        private static void SeedModbusDemo(AppDbContext db)
        {
            var service = new ModbusService
            {
                Name = "Demo-Server-TCP",
                Description = "Auto-created demo Modbus TCP server",
                Role = ModbusRole.Server,
                TransportType = ModbusTransportType.Tcp,
                Host = "127.0.0.1",
                Port = 5020,
                UnitId = 1,
                Enabled = true
            };

            var unit = new ModbusUnit { UnitId = 1, Description = "Default Unit" };
            service.Units.Add(unit);

            var serverPoint = new ModbusDataPoint
            {
                Name = "HR-100",
                RegisterType = ModbusRegisterType.HoldingRegister,
                Address = 100,
                Length = 1,
                DataType = ModbusDataType.UInt16,
                Scale = 1,
                Offset = 0,
                ReadOnly = false
            };

            serverPoint.Service = service;
            serverPoint.Unit = unit;
            unit.DataPoints.Add(serverPoint);
            service.DataPoints.Add(serverPoint);

            db.ModbusServices.Add(service);

            var master = new ModbusService
            {
                Name = "Demo-Master-TCP",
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

            Console.WriteLine("[DbInitializer] Demo Modbus 服务已写入 SQLite");
        }
    }
}
