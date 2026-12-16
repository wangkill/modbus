using System;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using ModbusPlatform.Infrastructure.Modbus;
using ModbusPlatform.Infrastructure.Persistence;
using ModbusPlatform.Infrastructure.Security;
using ModbusPlatform.Web.Data;

namespace ModbusPlatform.Web
{
    public class Startup
    {
        public Startup(IConfiguration configuration)
        {
            Configuration = configuration;
        }

        public IConfiguration Configuration { get; }

        public void ConfigureServices(IServiceCollection services)
        {
            services.AddDbContextFactory<AppDbContext>(options =>
                options.UseSqlite(Configuration.GetConnectionString("DefaultConnection")));

            services.AddSingleton<ITagValueStore, InMemoryTagValueStore>();
            services.AddSingleton<IModbusRuntimeManager, ModbusRuntimeManager>();

            services.AddScoped<IPasswordHasher<AppUser>, PasswordHasher<AppUser>>();
            services.AddScoped<IAuthService, AuthService>();
            services.AddScoped<IMenuService, MenuService>();
            services.AddHttpContextAccessor();

            services.AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
                .AddCookie(options =>
                {
                    options.LoginPath = "/Account/Login";
                    options.LogoutPath = "/Account/Logout";
                    options.AccessDeniedPath = "/Account/Login";
                    options.ExpireTimeSpan = TimeSpan.FromHours(8);
                    options.SlidingExpiration = true;
                    options.Cookie.HttpOnly = true;
                });

            services.AddAuthorization();

            services.AddAntiforgery(options =>
            {
                options.Cookie.Path = "/";
                options.Cookie.SecurePolicy = CookieSecurePolicy.SameAsRequest;
                options.Cookie.SameSite = SameSiteMode.Lax;
            });

            services.AddBootstrapBlazor();
            services.AddRazorPages();
            services.AddServerSideBlazor();
            services.AddSingleton<WeatherForecastService>();
        }

        public void Configure(IApplicationBuilder app, IWebHostEnvironment env)
        {
            if (env.IsDevelopment())
            {
                app.UseDeveloperExceptionPage();
            }
            else
            {
                app.UseExceptionHandler("/Error");
                app.UseHsts();
            }

            app.UseHttpsRedirection();
            app.UseStaticFiles();
            app.UseRouting();

            app.UseAuthentication();
            app.UseAuthorization();

            app.UseEndpoints(endpoints =>
            {
                endpoints.MapRazorPages();
                endpoints.MapBlazorHub();
                endpoints.MapFallbackToPage("/_Host");
            });

            var dbFactory = app.ApplicationServices.GetRequiredService<IDbContextFactory<AppDbContext>>();
            using (var db = dbFactory.CreateDbContext())
            {
                Console.WriteLine($"[Startup] Database Path: {System.IO.Path.GetFullPath(db.Database.GetDbConnection().DataSource)}");
                db.Database.Migrate();
                SeedData(db);
            }

            _ = Task.Run(async () => await AutoStartServicesAsync(app.ApplicationServices));
        }

        private static void SeedData(AppDbContext db)
        {
            SeedRbac(db);
            SeedModbusDemo(db);
        }

        private static void SeedRbac(AppDbContext db)
        {
            void EnsureMenu(string name, string icon, string path, int sortOrder, Guid? parentId = null)
            {
                var menu = db.AppMenus.FirstOrDefault(m => m.Name == name);
                if (menu == null)
                {
                    db.AppMenus.Add(new AppMenu
                    {
                        Name = name,
                        Icon = icon,
                        Path = path,
                        SortOrder = sortOrder,
                        ParentId = parentId,
                        Visible = true
                    });
                    db.SaveChanges();
                }
                else
                {
                    var changed = false;
                    if (menu.Path != path) { menu.Path = path; changed = true; }
                    if (menu.Icon != icon) { menu.Icon = icon; changed = true; }
                    if (menu.SortOrder != sortOrder) { menu.SortOrder = sortOrder; changed = true; }
                    if (menu.ParentId != parentId) { menu.ParentId = parentId; changed = true; }
                    if (!menu.Visible) { menu.Visible = true; changed = true; }
                    if (changed) db.SaveChanges();
                }
            }

            EnsureMenu("首页", "dashboard", "/", 1);
            EnsureMenu("服务管理", "api", "/services", 2);
            EnsureMenu("实时监控", "monitor", "/monitor", 3);
            EnsureMenu("系统管理", "setting", "/system", 4);
            var systemMenu = db.AppMenus.First(m => m.Name == "系统管理");
            EnsureMenu("用户管理", "user", "/sys/users", 1, systemMenu.Id);
            EnsureMenu("角色管理", "team", "/sys/roles", 2, systemMenu.Id);
            EnsureMenu("菜单管理", "menu", "/sys/menus", 3, systemMenu.Id);

            var adminRole = db.AppRoles.FirstOrDefault(r => r.Name == "Administrator");
            if (adminRole == null)
            {
                adminRole = new AppRole { Name = "Administrator", Description = "系统管理员" };
                db.AppRoles.Add(adminRole);
                db.SaveChanges();
            }

            var allMenuIds = db.AppMenus.Select(m => m.Id).ToList();
            var existingRoleMenuIds = db.RoleMenus
                .Where(rm => rm.RoleId == adminRole.Id)
                .Select(rm => rm.MenuId)
                .ToList();

            foreach (var mid in allMenuIds.Except(existingRoleMenuIds))
                db.RoleMenus.Add(new RoleMenu { RoleId = adminRole.Id, MenuId = mid });
            db.SaveChanges();

            var hasher = new PasswordHasher<AppUser>();
            var admin = db.AppUsers
                .Include(u => u.UserRoles)
                .FirstOrDefault(u => u.UserName == "admin");

            if (admin == null)
            {
                admin = new AppUser
                {
                    UserName = "admin",
                    DisplayName = "管理员",
                    Enabled = true
                };
                admin.PasswordHash = hasher.HashPassword(admin, "Admin@123");
                db.AppUsers.Add(admin);
                db.SaveChanges();
            }
            else
            {
                var verify = string.IsNullOrEmpty(admin.PasswordHash)
                    ? PasswordVerificationResult.Failed
                    : hasher.VerifyHashedPassword(admin, admin.PasswordHash, "Admin@123");

                if (verify == PasswordVerificationResult.Failed)
                {
                    admin.PasswordHash = hasher.HashPassword(admin, "Admin@123");
                    Console.WriteLine("[SeedRbac] admin password reset to Admin@123");
                }

                if (!admin.Enabled)
                {
                    admin.Enabled = true;
                    Console.WriteLine("[SeedRbac] admin re-enabled");
                }

                db.SaveChanges();
            }

            if (!db.UserRoles.Any(ur => ur.UserId == admin.Id && ur.RoleId == adminRole.Id))
            {
                db.UserRoles.Add(new UserRole { UserId = admin.Id, RoleId = adminRole.Id });
                db.SaveChanges();
            }

            Console.WriteLine("[SeedRbac] Admin account ready: admin / Admin@123");
        }

        private static void SeedModbusDemo(AppDbContext db)
        {
            if (!db.ModbusServices.Any(x => x.Name == "Demo-Server-TCP"))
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

                var dp = new ModbusDataPoint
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

                dp.Service = service;
                dp.Unit = unit;
                unit.DataPoints.Add(dp);
                service.DataPoints.Add(dp);

                db.ModbusServices.Add(service);
                db.SaveChanges();
            }

            if (!db.ModbusServices.Any(x => x.Name == "Demo-Master-TCP"))
            {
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

                var dp = new ModbusDataPoint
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

                dp.Service = master;
                master.DataPoints.Add(dp);

                db.ModbusServices.Add(master);
                db.SaveChanges();
            }
        }

        private static async Task AutoStartServicesAsync(IServiceProvider sp)
        {
            try
            {
                var dbFactory = sp.GetRequiredService<IDbContextFactory<AppDbContext>>();
                var mgr = sp.GetRequiredService<IModbusRuntimeManager>();

                using var db = dbFactory.CreateDbContext();
                var services = db.ModbusServices.Where(s => s.Enabled).ToList();

                foreach (var s in services)
                {
                    try
                    {
                        await mgr.StartAsync(s.Id);
                        Console.WriteLine($"[AutoStart] Started: {s.Name} ({s.Role}/{s.TransportType})");
                    }
                    catch (Exception ex)
                    {
                        Console.WriteLine($"[AutoStart] Failed to start {s.Name}: {ex.Message}");
                    }
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[AutoStart] Error: {ex.Message}");
            }
        }
    }
}
