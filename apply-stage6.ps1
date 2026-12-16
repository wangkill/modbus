# ============================================================
# 阶段 6 修复：Infrastructure 加 FrameworkReference + 补全 Startup 种子
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

function Write-File($path, $content) {
    $dir = Split-Path $path -Parent
    if ($dir -and !(Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Set-Content -Path $path -Value $content -Encoding UTF8
}

# ---------- 1. 修复 Infrastructure.csproj：加 FrameworkReference ----------
$infraProj = "ModbusPlatform.Infrastructure/ModbusPlatform.Infrastructure.csproj"
if (!(Test-Path $infraProj)) {
    throw "找不到 $infraProj，请确认在解决方案根目录执行本脚本。"
}

$content = Get-Content $infraProj -Raw -Encoding UTF8

if ($content -notmatch "Microsoft\.AspNetCore\.App") {
    $content = $content -replace '(<Project Sdk="Microsoft\.NET\.Sdk">)', "`$1`r`n`r`n  <ItemGroup>`r`n    <FrameworkReference Include=`"Microsoft.AspNetCore.App`" />`r`n  </ItemGroup>"
    Set-Content -Path $infraProj -Value $content -Encoding UTF8
    Write-Host "已为 Infrastructure.csproj 添加 <FrameworkReference Include=`"Microsoft.AspNetCore.App`" />" -ForegroundColor Green
} else {
    Write-Host "FrameworkReference 已存在，跳过。" -ForegroundColor Yellow
}

# ---------- 2. 补全 Startup.cs（含完整 Modbus 种子） ----------
Write-File "ModbusPlatform.Web/Startup.cs" @'
using System;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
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
            if (!db.AppMenus.Any())
            {
                var dashboard = new AppMenu { Name = "首页", Icon = "dashboard", Path = "/", SortOrder = 1 };
                var servicesMenu = new AppMenu { Name = "服务管理", Icon = "api", Path = "/services", SortOrder = 2 };
                var monitor = new AppMenu { Name = "实时监控", Icon = "monitor", Path = "/monitor", SortOrder = 3 };
                var system = new AppMenu { Name = "系统管理", Icon = "setting", Path = "/system", SortOrder = 4 };

                var users = new AppMenu { Name = "用户管理", Icon = "user", Path = "/system/users", Parent = system, SortOrder = 1 };
                var roles = new AppMenu { Name = "角色管理", Icon = "team", Path = "/system/roles", Parent = system, SortOrder = 2 };
                var menus = new AppMenu { Name = "菜单管理", Icon = "menu", Path = "/system/menus", Parent = system, SortOrder = 3 };

                db.AppMenus.AddRange(dashboard, servicesMenu, monitor, system, users, roles, menus);
                db.SaveChanges();
            }

            if (!db.AppRoles.Any())
            {
                var adminRole = new AppRole { Name = "Administrator", Description = "系统管理员" };
                db.AppRoles.Add(adminRole);
                db.SaveChanges();

                var allMenus = db.AppMenus.ToList();
                foreach (var m in allMenus)
                    db.RoleMenus.Add(new RoleMenu { RoleId = adminRole.Id, MenuId = m.Id });
                db.SaveChanges();
            }

            if (!db.AppUsers.Any())
            {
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

                var role = db.AppRoles.First(r => r.Name == "Administrator");
                db.UserRoles.Add(new UserRole { UserId = admin.Id, RoleId = role.Id });
                db.SaveChanges();
            }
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
'@

# ---------- 3. 重新构建 ----------
Write-Host ">>> 重新构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建仍然失败，请查看上面的错误信息"
}

# ---------- 4. 重新执行迁移 ----------
Write-Host ">>> 生成迁移..." -ForegroundColor Cyan
$migDir = "ModbusPlatform.Infrastructure/Migrations"
$existing = Get-ChildItem $migDir -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "AddRbacAuth" }
if ($existing) {
    Write-Host "检测到已有 AddRbacAuth 迁移，跳过 migrations add" -ForegroundColor Yellow
} else {
    dotnet ef migrations add AddRbacAuth --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
    if ($LASTEXITCODE -ne 0) { throw "migrations add 失败" }
}

Write-Host ">>> 应用迁移..." -ForegroundColor Cyan
dotnet ef database update --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
if ($LASTEXITCODE -ne 0) { throw "database update 失败" }

# ---------- 5. 提交推送 ----------
Write-Host ">>> 提交并推送修复..." -ForegroundColor Cyan
git add ModbusPlatform.Infrastructure/ModbusPlatform.Infrastructure.csproj
git add ModbusPlatform.Web/Startup.cs
git add ModbusPlatform.Infrastructure/Migrations 2>$null

# 如果前面只加了部分文件，用 git add . 兜底
git add .
git commit -m "fix(auth): reference ASP.NET Core in Infrastructure and complete seed data"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 修复完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 5