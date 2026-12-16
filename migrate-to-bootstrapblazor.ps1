# ============================================================
# Ant Design Blazor -> BootstrapBlazor 迁移脚本
# 适配 .NET 5.0，保留所有业务功能与登录/种子逻辑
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

# ---------- 1. 替换 NuGet 包 ----------
Write-Host ">>> 移除 AntDesign，安装 BootstrapBlazor..." -ForegroundColor Cyan

dotnet remove ModbusPlatform.Web package AntDesign 2>$null

dotnet add ModbusPlatform.Web package BootstrapBlazor --version "5.*"
if ($LASTEXITCODE -ne 0) {
    Write-Host "5.* 安装失败，尝试固定版本 5.6.1..." -ForegroundColor Yellow
    dotnet add ModbusPlatform.Web package BootstrapBlazor --version 5.6.1
}
if ($LASTEXITCODE -ne 0) {
    throw "BootstrapBlazor 安装失败，请检查 NuGet 源或网络。"
}

# 抑制 Web 项目的 System.IO.Ports net5.0 警告
$webProj = "ModbusPlatform.Web/ModbusPlatform.Web.csproj"
if (Test-Path $webProj) {
    $c = Get-Content $webProj -Raw -Encoding UTF8
    if ($c -notmatch "SuppressTfmSupportBuildWarnings") {
        $c = $c -replace '(<TargetFramework>net5\.0</TargetFramework>)', "`$1`r`n    <SuppressTfmSupportBuildWarnings>true</SuppressTfmSupportBuildWarnings>"
        Set-Content -Path $webProj -Value $c -Encoding UTF8
        Write-Host "已为 Web 项目添加 SuppressTfmSupportBuildWarnings" -ForegroundColor Green
    }
}

# ---------- 2. Startup.cs ----------
Write-File "ModbusPlatform.Web/Startup.cs" @'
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
'@

# ---------- 3. _Imports.razor ----------
Write-File "ModbusPlatform.Web/_Imports.razor" @'
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Net.Http
@using System.Threading
@using System.Threading.Tasks
@using Microsoft.AspNetCore.Authorization
@using Microsoft.AspNetCore.Components.Authorization
@using Microsoft.AspNetCore.Components.Forms
@using Microsoft.AspNetCore.Components.Routing
@using Microsoft.AspNetCore.Components.Web
@using Microsoft.JSInterop
@using ModbusPlatform.Web
@using ModbusPlatform.Web.Shared
@using BootstrapBlazor.Components
'@

# ---------- 4. _Host.cshtml ----------
Write-File "ModbusPlatform.Web/Pages/_Host.cshtml" @'
@page "/_Host"
@namespace ModbusPlatform.Web.Pages
@addTagHelper *, Microsoft.AspNetCore.Mvc.TagHelpers
@{
    Layout = null;
}

<!DOCTYPE html>
<html lang="zh-CN">
<head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>ModbusPlatform</title>
    <base href="~/" />
    <link rel="stylesheet" href="_content/BootstrapBlazor/css/bootstrap.blazor.bundle.min.css" />
</head>
<body>
    <component type="typeof(App)" render-mode="ServerPrerendered" />

    <div id="blazor-error-ui" style="display:none; position:fixed; bottom:0; left:0; right:0; background:#ff4d4f; color:#fff; padding:12px; text-align:center; z-index:9999;">
        发生未处理错误。
        <a href="" class="reload" style="color:#fff; text-decoration:underline;">重新加载</a>
        <a class="dismiss" style="color:#fff; margin-left:12px; cursor:pointer;">✕</a>
    </div>

    <script src="_framework/blazor.server.js"></script>
    <script src="_content/BootstrapBlazor/js/bootstrap.blazor.bundle.min.js"></script>
</body>
</html>
'@

# ---------- 5. App.razor ----------
Write-File "ModbusPlatform.Web/App.razor" @'
<CascadingAuthenticationState>
    <BootstrapBlazorRoot>
        <Router AppAssembly="@typeof(Program).Assembly">
            <Found Context="routeData">
                <AuthorizeRouteView RouteData="@routeData" DefaultLayout="@typeof(MainLayout)">
                    <NotAuthorized>
                        <RedirectToLogin />
                    </NotAuthorized>
                </AuthorizeRouteView>
            </Found>
            <NotFound>
                <LayoutView Layout="@typeof(MainLayout)">
                    <div class="alert alert-warning">抱歉，没有找到该页面。</div>
                </LayoutView>
            </NotFound>
        </Router>
    </BootstrapBlazorRoot>
</CascadingAuthenticationState>
'@

# ---------- 6. MainLayout.razor ----------
Write-File "ModbusPlatform.Web/Shared/MainLayout.razor" @'
@inherits LayoutComponentBase
@using Microsoft.AspNetCore.Components.Authorization
@using System.Security.Claims

<div class="d-flex" style="min-height: 100vh; background: #f5f7fa;">
    <NavMenu />
    <div class="flex-grow-1 d-flex flex-column" style="min-width: 0;">
        <header class="bg-white border-bottom d-flex justify-content-between align-items-center px-4" style="height: 56px; box-shadow: 0 1px 4px rgba(0,21,41,.08);">
            <div class="fw-semibold text-dark">Modbus 管理平台</div>
            <div class="d-flex align-items-center gap-3">
                <span class="text-muted small">@_displayName</span>
                <a href="/Account/Logout" class="text-danger text-decoration-none small">退出登录</a>
            </div>
        </header>
        <main class="flex-grow-1 p-4">
            @Body
        </main>
    </div>
</div>

@code {
    [CascadingParameter] private Task<AuthenticationState> AuthenticationStateTask { get; set; }
    private string _displayName = "用户";

    protected override async Task OnInitializedAsync()
    {
        try
        {
            if (AuthenticationStateTask != null)
            {
                var state = await AuthenticationStateTask;
                _displayName = state.User.FindFirst("DisplayName")?.Value
                    ?? state.User.Identity?.Name
                    ?? "用户";
            }
        }
        catch
        {
            _displayName = "用户";
        }
    }
}
'@

# ---------- 7. NavMenu.razor ----------
Write-File "ModbusPlatform.Web/Shared/NavMenu.razor" @'
@using System.Security.Claims
@using Microsoft.AspNetCore.Components.Authorization
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Domain.Entities
@inject IMenuService MenuService

<div class="d-flex flex-column flex-shrink-0 p-2 bg-dark text-white" style="width: 220px; min-height: 100vh;">
    <div class="px-2 py-3 mb-2 border-bottom border-secondary">
        <span class="fs-5 fw-semibold">Modbus 平台</span>
    </div>
    <ul class="nav nav-pills flex-column mb-auto">
        @foreach (var menu in _menus)
        {
            if (menu.Children != null && menu.Children.Count > 0)
            {
                <li class="nav-item mb-1">
                    <div class="text-secondary small px-3 py-1">@menu.Name</div>
                    @foreach (var child in menu.Children)
                    {
                        <a href="@child.Path" class="nav-link text-white">
                            @child.Name
                        </a>
                    }
                </li>
            }
            else
            {
                <li class="nav-item mb-1">
                    <a href="@menu.Path" class="nav-link text-white">
                        @menu.Name
                    </a>
                </li>
            }
        }
    </ul>
</div>

@code {
    private List<AppMenu> _menus = new();

    [CascadingParameter] private Task<AuthenticationState> AuthenticationStateTask { get; set; }

    protected override async Task OnInitializedAsync()
    {
        try
        {
            var authState = await AuthenticationStateTask;
            var userIdStr = authState.User.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (Guid.TryParse(userIdStr, out var userId))
            {
                _menus = await MenuService.GetMenusForUserAsync(userId);
            }
        }
        catch (Exception ex)
        {
            Console.WriteLine($"[NavMenu] load failed: {ex.Message}");
        }
    }
}
'@

# ---------- 8. Index.razor ----------
Write-File "ModbusPlatform.Web/Pages/Index.razor" @'
@page "/"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager

<PageTitle>首页</PageTitle>

<h3 class="mb-4">欢迎使用 Modbus 管理平台</h3>

<div class="row g-3 mb-4">
    <div class="col-6 col-md-3">
        <div class="card text-center h-100">
            <div class="card-body">
                <div class="text-muted small">服务总数</div>
                <div class="fs-2 fw-bold text-primary mt-2">@_totalServices</div>
            </div>
        </div>
    </div>
    <div class="col-6 col-md-3">
        <div class="card text-center h-100">
            <div class="card-body">
                <div class="text-muted small">运行中</div>
                <div class="fs-2 fw-bold text-success mt-2">@_runningCount</div>
            </div>
        </div>
    </div>
    <div class="col-6 col-md-3">
        <div class="card text-center h-100">
            <div class="card-body">
                <div class="text-muted small">Server 数量</div>
                <div class="fs-2 fw-bold text-info mt-2">@_serverCount</div>
            </div>
        </div>
    </div>
    <div class="col-6 col-md-3">
        <div class="card text-center h-100">
            <div class="card-body">
                <div class="text-muted small">Master 数量</div>
                <div class="fs-2 fw-bold text-warning mt-2">@_masterCount</div>
            </div>
        </div>
    </div>
</div>

<div class="card">
    <div class="card-header bg-white fw-semibold">快速入口</div>
    <div class="card-body">
        <div class="row g-3">
            <div class="col-6 col-md-3">
                <a href="/services" class="d-block p-3 text-center text-decoration-none rounded bg-light border">
                    <div class="fs-3 mb-1">🔌</div>
                    <div class="fw-semibold text-dark">服务管理</div>
                    <div class="text-muted small">配置 Server 和 Master</div>
                </a>
            </div>
            <div class="col-6 col-md-3">
                <a href="/monitor" class="d-block p-3 text-center text-decoration-none rounded bg-light border">
                    <div class="fs-3 mb-1">📊</div>
                    <div class="fw-semibold text-dark">实时监控</div>
                    <div class="text-muted small">查看数据点当前值</div>
                </a>
            </div>
            <div class="col-6 col-md-3">
                <a href="/sys/users" class="d-block p-3 text-center text-decoration-none rounded bg-light border">
                    <div class="fs-3 mb-1">👥</div>
                    <div class="fw-semibold text-dark">用户管理</div>
                    <div class="text-muted small">管理系统用户</div>
                </a>
            </div>
            <div class="col-6 col-md-3">
                <a href="/sys/roles" class="d-block p-3 text-center text-decoration-none rounded bg-light border">
                    <div class="fs-3 mb-1">🔐</div>
                    <div class="fw-semibold text-dark">角色管理</div>
                    <div class="text-muted small">配置角色与权限</div>
                </a>
            </div>
        </div>
    </div>
</div>

@code {
    private int _totalServices;
    private int _runningCount;
    private int _serverCount;
    private int _masterCount;

    protected override async Task OnInitializedAsync()
    {
        using var db = DbFactory.CreateDbContext();
        var services = await db.ModbusServices.ToListAsync();
        _totalServices = services.Count;
        _serverCount = services.Count(s => s.Role == ModbusRole.Server);
        _masterCount = services.Count(s => s.Role == ModbusRole.Master);
        _runningCount = services.Count(s => RuntimeManager.IsRunning(s.Id));
    }
}
'@

# ---------- 9. Users.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Users.razor" @'
@page "/sys/users"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.AspNetCore.Identity
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IPasswordHasher<AppUser> PasswordHasher

<PageTitle>用户管理</PageTitle>

<div class="d-flex justify-content-between align-items-center mb-3">
    <h3 class="mb-0">用户管理</h3>
    <button class="btn btn-primary" @onclick="OpenCreate">新建用户</button>
</div>

<div class="table-responsive">
    <table class="table table-striped table-hover align-middle">
        <thead class="table-light">
            <tr>
                <th>用户名</th>
                <th>显示名</th>
                <th>角色</th>
                <th>状态</th>
                <th style="width: 160px;">操作</th>
            </tr>
        </thead>
        <tbody>
            @foreach (var row in _rows)
            {
                <tr>
                    <td>@row.UserName</td>
                    <td>@row.DisplayName</td>
                    <td>@row.RoleNames</td>
                    <td>
                        @if (row.Enabled)
                        {
                            <span class="badge bg-success">启用</span>
                        }
                        else
                        {
                            <span class="badge bg-secondary">禁用</span>
                        }
                    </td>
                    <td>
                        <button class="btn btn-sm btn-outline-primary me-1" @onclick="() => OpenEdit(row)">编辑</button>
                        <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteAsync(row)">删除</button>
                    </td>
                </tr>
            }
        </tbody>
    </table>
</div>

@if (_visible)
{
    <div class="modal fade show d-block" tabindex="-1" style="background-color: rgba(0,0,0,0.5);">
        <div class="modal-dialog modal-dialog-centered">
            <div class="modal-content">
                <div class="modal-header">
                    <h5 class="modal-title">@_modalTitle</h5>
                    <button type="button" class="btn-close" @onclick="CloseModal"></button>
                </div>
                <div class="modal-body">
                    <div class="mb-3">
                        <label class="form-label">用户名</label>
                        <input class="form-control" disabled="@_isEdit" @bind="_model.UserName" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">显示名</label>
                        <input class="form-control" @bind="_model.DisplayName" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">密码 @(_isEdit ? "(留空则不修改)" : "")</label>
                        <input type="password" class="form-control" @bind="_model.Password" />
                    </div>
                    <div class="form-check mb-3">
                        <input type="checkbox" class="form-check-input" id="userEnabled" @bind="_model.Enabled" />
                        <label class="form-check-label" for="userEnabled">启用</label>
                    </div>
                    <div class="mb-2">
                        <label class="form-label">角色</label>
                        @foreach (var r in _allRoles)
                        {
                            <div class="form-check">
                                <input type="checkbox" class="form-check-input"
                                       id="@($"role_{r.Id}")"
                                       checked="@_model.RoleIds.Contains(r.Id)"
                                       @onchange="e => ToggleRole(r.Id, (bool)e.Value)" />
                                <label class="form-check-label" for="@($"role_{r.Id}")">
                                    @r.Name <span class="text-muted small ms-2">@r.Description</span>
                                </label>
                            </div>
                        }
                    </div>
                </div>
                <div class="modal-footer">
                    <button class="btn btn-secondary" @onclick="CloseModal">取消</button>
                    <button class="btn btn-primary" disabled="@_saving" @onclick="SaveAsync">保存</button>
                </div>
            </div>
        </div>
    </div>
}

@code {
    private List<UserRow> _rows = new();
    private List<AppRole> _allRoles = new();
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建用户";
    private UserModel _model = new UserModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync() => await LoadAsync();

    private async Task LoadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _allRoles = await db.AppRoles.OrderBy(r => r.Name).ToListAsync();
        var users = await db.AppUsers
            .Include(u => u.UserRoles).ThenInclude(ur => ur.Role)
            .OrderBy(u => u.UserName)
            .ToListAsync();

        _rows = users.Select(u => new UserRow
        {
            Id = u.Id,
            UserName = u.UserName,
            DisplayName = u.DisplayName ?? "",
            Enabled = u.Enabled,
            RoleNames = string.Join(", ", u.UserRoles.Select(ur => ur.Role.Name)),
            RoleIds = u.UserRoles.Select(ur => ur.RoleId).ToList()
        }).ToList();
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建用户";
        _model = new UserModel { Enabled = true, RoleIds = new List<Guid>() };
        _visible = true;
    }

    private void OpenEdit(UserRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑用户";
        _model = new UserModel
        {
            UserName = row.UserName,
            DisplayName = row.DisplayName,
            Enabled = row.Enabled,
            Password = "",
            RoleIds = new List<Guid>(row.RoleIds)
        };
        _visible = true;
    }

    private void CloseModal() => _visible = false;

    private void ToggleRole(Guid roleId, bool isChecked)
    {
        if (isChecked)
        {
            if (!_model.RoleIds.Contains(roleId)) _model.RoleIds.Add(roleId);
        }
        else
        {
            _model.RoleIds.Remove(roleId);
        }
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.UserName)) return;
        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();
            if (_isEdit && _editingId.HasValue)
            {
                var user = await db.AppUsers.Include(u => u.UserRoles).FirstOrDefaultAsync(u => u.Id == _editingId.Value);
                if (user == null) return;
                user.DisplayName = _model.DisplayName;
                user.Enabled = _model.Enabled;
                if (!string.IsNullOrEmpty(_model.Password))
                    user.PasswordHash = PasswordHasher.HashPassword(user, _model.Password);
                db.UserRoles.RemoveRange(user.UserRoles);
                foreach (var rid in _model.RoleIds)
                    db.UserRoles.Add(new UserRole { UserId = user.Id, RoleId = rid });
            }
            else
            {
                if (string.IsNullOrWhiteSpace(_model.Password)) return;
                var user = new AppUser
                {
                    UserName = _model.UserName,
                    DisplayName = _model.DisplayName,
                    Enabled = _model.Enabled
                };
                user.PasswordHash = PasswordHasher.HashPassword(user, _model.Password);
                db.AppUsers.Add(user);
                await db.SaveChangesAsync();
                foreach (var rid in _model.RoleIds)
                    db.UserRoles.Add(new UserRole { UserId = user.Id, RoleId = rid });
            }
            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally { _saving = false; }
    }

    private async Task DeleteAsync(UserRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var user = await db.AppUsers.FirstOrDefaultAsync(u => u.Id == row.Id);
        if (user != null)
        {
            db.AppUsers.Remove(user);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class UserRow
    {
        public Guid Id { get; set; }
        public string UserName { get; set; }
        public string DisplayName { get; set; }
        public string RoleNames { get; set; }
        public bool Enabled { get; set; }
        public List<Guid> RoleIds { get; set; }
    }

    public class UserModel
    {
        public string UserName { get; set; }
        public string DisplayName { get; set; }
        public string Password { get; set; }
        public bool Enabled { get; set; } = true;
        public List<Guid> RoleIds { get; set; } = new List<Guid>();
    }
}
'@

# ---------- 10. Roles.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Roles.razor" @'
@page "/sys/roles"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory

<PageTitle>角色管理</PageTitle>

<div class="d-flex justify-content-between align-items-center mb-3">
    <h3 class="mb-0">角色管理</h3>
    <button class="btn btn-primary" @onclick="OpenCreate">新建角色</button>
</div>

<div class="table-responsive">
    <table class="table table-striped table-hover align-middle">
        <thead class="table-light">
            <tr>
                <th>角色名</th>
                <th>描述</th>
                <th>已分配菜单</th>
                <th style="width: 160px;">操作</th>
            </tr>
        </thead>
        <tbody>
            @foreach (var row in _rows)
            {
                <tr>
                    <td>@row.Name</td>
                    <td>@row.Description</td>
                    <td>@row.MenuNames</td>
                    <td>
                        <button class="btn btn-sm btn-outline-primary me-1" @onclick="() => OpenEdit(row)">编辑</button>
                        <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteAsync(row)">删除</button>
                    </td>
                </tr>
            }
        </tbody>
    </table>
</div>

@if (_visible)
{
    <div class="modal fade show d-block" tabindex="-1" style="background-color: rgba(0,0,0,0.5);">
        <div class="modal-dialog modal-dialog-centered">
            <div class="modal-content">
                <div class="modal-header">
                    <h5 class="modal-title">@_modalTitle</h5>
                    <button type="button" class="btn-close" @onclick="CloseModal"></button>
                </div>
                <div class="modal-body">
                    <div class="mb-3">
                        <label class="form-label">角色名</label>
                        <input class="form-control" @bind="_model.Name" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">描述</label>
                        <input class="form-control" @bind="_model.Description" />
                    </div>
                    <div class="mb-2">
                        <label class="form-label">分配菜单</label>
                        <div class="border rounded p-2" style="max-height: 300px; overflow-y: auto;">
                            @foreach (var item in _flatMenus)
                            {
                                <div class="form-check" style="padding-left: @(item.Level * 20 + 12)px;">
                                    <input type="checkbox" class="form-check-input"
                                           id="@($"menu_{item.Id}")"
                                           checked="@_model.MenuIds.Contains(item.Id)"
                                           @onchange="e => ToggleMenu(item.Id, (bool)e.Value)" />
                                    <label class="form-check-label" for="@($"menu_{item.Id}")">@item.Name</label>
                                </div>
                            }
                        </div>
                    </div>
                </div>
                <div class="modal-footer">
                    <button class="btn btn-secondary" @onclick="CloseModal">取消</button>
                    <button class="btn btn-primary" disabled="@_saving" @onclick="SaveAsync">保存</button>
                </div>
            </div>
        </div>
    </div>
}

@code {
    private List<RoleRow> _rows = new();
    private List<FlatMenu> _flatMenus = new();
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建角色";
    private RoleModel _model = new RoleModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync() => await LoadAsync();

    private async Task LoadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        var allMenus = await db.AppMenus.OrderBy(m => m.SortOrder).ToListAsync();
        _flatMenus = FlattenMenus(allMenus, null, 0);

        var roles = await db.AppRoles
            .Include(r => r.RoleMenus).ThenInclude(rm => rm.Menu)
            .OrderBy(r => r.Name)
            .ToListAsync();

        _rows = roles.Select(r => new RoleRow
        {
            Id = r.Id,
            Name = r.Name,
            Description = r.Description ?? "",
            MenuNames = string.Join(", ", r.RoleMenus.Select(rm => rm.Menu.Name)),
            MenuIds = r.RoleMenus.Select(rm => rm.MenuId).ToList()
        }).ToList();
    }

    private List<FlatMenu> FlattenMenus(List<AppMenu> all, Guid? parentId, int level)
    {
        var result = new List<FlatMenu>();
        foreach (var m in all.Where(x => x.ParentId == parentId).OrderBy(x => x.SortOrder))
        {
            result.Add(new FlatMenu { Id = m.Id, Name = m.Name, Level = level });
            result.AddRange(FlattenMenus(all, m.Id, level + 1));
        }
        return result;
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建角色";
        _model = new RoleModel { MenuIds = new List<Guid>() };
        _visible = true;
    }

    private void OpenEdit(RoleRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑角色";
        _model = new RoleModel
        {
            Name = row.Name,
            Description = row.Description,
            MenuIds = new List<Guid>(row.MenuIds)
        };
        _visible = true;
    }

    private void CloseModal() => _visible = false;

    private void ToggleMenu(Guid menuId, bool isChecked)
    {
        if (isChecked)
        {
            if (!_model.MenuIds.Contains(menuId)) _model.MenuIds.Add(menuId);
        }
        else
        {
            _model.MenuIds.Remove(menuId);
        }
    }

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.Name)) return;
        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();
            if (_isEdit && _editingId.HasValue)
            {
                var role = await db.AppRoles.Include(r => r.RoleMenus).FirstOrDefaultAsync(r => r.Id == _editingId.Value);
                if (role == null) return;
                role.Name = _model.Name;
                role.Description = _model.Description;
                db.RoleMenus.RemoveRange(role.RoleMenus);
                foreach (var mid in _model.MenuIds)
                    db.RoleMenus.Add(new RoleMenu { RoleId = role.Id, MenuId = mid });
            }
            else
            {
                var role = new AppRole { Name = _model.Name, Description = _model.Description };
                db.AppRoles.Add(role);
                await db.SaveChangesAsync();
                foreach (var mid in _model.MenuIds)
                    db.RoleMenus.Add(new RoleMenu { RoleId = role.Id, MenuId = mid });
            }
            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally { _saving = false; }
    }

    private async Task DeleteAsync(RoleRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var role = await db.AppRoles.FirstOrDefaultAsync(r => r.Id == row.Id);
        if (role != null)
        {
            db.AppRoles.Remove(role);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class RoleRow
    {
        public Guid Id { get; set; }
        public string Name { get; set; }
        public string Description { get; set; }
        public string MenuNames { get; set; }
        public List<Guid> MenuIds { get; set; }
    }

    public class RoleModel
    {
        public string Name { get; set; }
        public string Description { get; set; }
        public List<Guid> MenuIds { get; set; } = new List<Guid>();
    }

    public class FlatMenu
    {
        public Guid Id { get; set; }
        public string Name { get; set; }
        public int Level { get; set; }
    }
}
'@

# ---------- 11. Menus.razor ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Menus.razor" @'
@page "/sys/menus"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory

<PageTitle>菜单管理</PageTitle>

<div class="d-flex justify-content-between align-items-center mb-3">
    <h3 class="mb-0">菜单管理</h3>
    <button class="btn btn-primary" @onclick="OpenCreate">新建菜单</button>
</div>

<div class="table-responsive">
    <table class="table table-striped table-hover align-middle">
        <thead class="table-light">
            <tr>
                <th>名称</th>
                <th>路径</th>
                <th>图标</th>
                <th>排序</th>
                <th>可见</th>
                <th style="width: 160px;">操作</th>
            </tr>
        </thead>
        <tbody>
            @foreach (var row in _rows)
            {
                <tr>
                    <td>@row.IndentName</td>
                    <td>@row.Path</td>
                    <td>@row.Icon</td>
                    <td>@row.SortOrder</td>
                    <td>
                        @if (row.Visible)
                        {
                            <span class="badge bg-success">是</span>
                        }
                        else
                        {
                            <span class="badge bg-secondary">否</span>
                        }
                    </td>
                    <td>
                        <button class="btn btn-sm btn-outline-primary me-1" @onclick="() => OpenEdit(row)">编辑</button>
                        <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteAsync(row)">删除</button>
                    </td>
                </tr>
            }
        </tbody>
    </table>
</div>

@if (_visible)
{
    <div class="modal fade show d-block" tabindex="-1" style="background-color: rgba(0,0,0,0.5);">
        <div class="modal-dialog modal-dialog-centered">
            <div class="modal-content">
                <div class="modal-header">
                    <h5 class="modal-title">@_modalTitle</h5>
                    <button type="button" class="btn-close" @onclick="CloseModal"></button>
                </div>
                <div class="modal-body">
                    <div class="mb-3">
                        <label class="form-label">名称</label>
                        <input class="form-control" @bind="_model.Name" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">路径</label>
                        <input class="form-control" @bind="_model.Path" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">图标</label>
                        <input class="form-control" @bind="_model.Icon" />
                    </div>
                    <div class="mb-3">
                        <label class="form-label">父级菜单</label>
                        <select class="form-select"
                                @onchange="e => _model.ParentId = string.IsNullOrEmpty(e.Value?.ToString()) ? (Guid?)null : Guid.Parse(e.Value.ToString())">
                            <option value="">-- 无（顶级菜单） --</option>
                            @foreach (var m in _parentOptions)
                            {
                                <option value="@m.Id" selected="@(_model.ParentId == m.Id)">@m.Name</option>
                            }
                        </select>
                    </div>
                    <div class="mb-3">
                        <label class="form-label">排序</label>
                        <input type="number" class="form-control" @bind="_model.SortOrder" />
                    </div>
                    <div class="form-check mb-2">
                        <input type="checkbox" class="form-check-input" id="menuVisible" @bind="_model.Visible" />
                        <label class="form-check-label" for="menuVisible">可见</label>
                    </div>
                </div>
                <div class="modal-footer">
                    <button class="btn btn-secondary" @onclick="CloseModal">取消</button>
                    <button class="btn btn-primary" disabled="@_saving" @onclick="SaveAsync">保存</button>
                </div>
            </div>
        </div>
    </div>
}

@code {
    private List<MenuRow> _rows = new();
    private List<AppMenu> _parentOptions = new();
    private bool _visible = false;
    private bool _saving = false;
    private bool _isEdit = false;
    private string _modalTitle = "新建菜单";
    private MenuModel _model = new MenuModel();
    private Guid? _editingId;

    protected override async Task OnInitializedAsync() => await LoadAsync();

    private async Task LoadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        var all = await db.AppMenus.OrderBy(m => m.SortOrder).ToListAsync();
        _rows = Flatten(all, null, 0, "");
        _parentOptions = all.Where(m => m.ParentId == null).ToList();
    }

    private List<MenuRow> Flatten(List<AppMenu> all, Guid? parentId, int level, string prefix)
    {
        var result = new List<MenuRow>();
        foreach (var m in all.Where(x => x.ParentId == parentId).OrderBy(x => x.SortOrder))
        {
            result.Add(new MenuRow
            {
                Id = m.Id,
                IndentName = prefix + (level > 0 ? "├─ " : "") + m.Name,
                Name = m.Name,
                Path = m.Path ?? "",
                Icon = m.Icon ?? "",
                SortOrder = m.SortOrder,
                Visible = m.Visible,
                ParentId = m.ParentId
            });
            result.AddRange(Flatten(all, m.Id, level + 1, prefix + "  "));
        }
        return result;
    }

    private void OpenCreate()
    {
        _isEdit = false;
        _editingId = null;
        _modalTitle = "新建菜单";
        _model = new MenuModel { SortOrder = 0, Visible = true };
        _visible = true;
    }

    private void OpenEdit(MenuRow row)
    {
        _isEdit = true;
        _editingId = row.Id;
        _modalTitle = "编辑菜单";
        _model = new MenuModel
        {
            Name = row.Name,
            Path = row.Path,
            Icon = row.Icon,
            SortOrder = row.SortOrder,
            Visible = row.Visible,
            ParentId = row.ParentId
        };
        _visible = true;
    }

    private void CloseModal() => _visible = false;

    private async Task SaveAsync()
    {
        if (string.IsNullOrWhiteSpace(_model.Name)) return;
        _saving = true;
        try
        {
            using var db = DbFactory.CreateDbContext();
            if (_isEdit && _editingId.HasValue)
            {
                var menu = await db.AppMenus.FirstOrDefaultAsync(m => m.Id == _editingId.Value);
                if (menu == null) return;
                menu.Name = _model.Name;
                menu.Path = _model.Path;
                menu.Icon = _model.Icon;
                menu.SortOrder = _model.SortOrder;
                menu.Visible = _model.Visible;
                menu.ParentId = _model.ParentId;
            }
            else
            {
                db.AppMenus.Add(new AppMenu
                {
                    Name = _model.Name,
                    Path = _model.Path,
                    Icon = _model.Icon,
                    SortOrder = _model.SortOrder,
                    Visible = _model.Visible,
                    ParentId = _model.ParentId
                });
            }
            await db.SaveChangesAsync();
            _visible = false;
            await LoadAsync();
        }
        finally { _saving = false; }
    }

    private async Task DeleteAsync(MenuRow row)
    {
        using var db = DbFactory.CreateDbContext();
        var menu = await db.AppMenus.FirstOrDefaultAsync(m => m.Id == row.Id);
        if (menu != null)
        {
            db.AppMenus.Remove(menu);
            await db.SaveChangesAsync();
        }
        await LoadAsync();
    }

    public class MenuRow
    {
        public Guid Id { get; set; }
        public string IndentName { get; set; }
        public string Name { get; set; }
        public string Path { get; set; }
        public string Icon { get; set; }
        public int SortOrder { get; set; }
        public bool Visible { get; set; }
        public Guid? ParentId { get; set; }
    }

    public class MenuModel
    {
        public string Name { get; set; }
        public string Path { get; set; }
        public string Icon { get; set; }
        public Guid? ParentId { get; set; }
        public int SortOrder { get; set; }
        public bool Visible { get; set; } = true;
    }
}
'@

# ---------- 12. 清理缓存并构建 ----------
Write-Host ">>> 清理 bin/obj/.vs..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建项目..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 13. 提交并推送 ----------
Write-Host ">>> 提交并推送到 Git..." -ForegroundColor Cyan
git add .
git commit -m "refactor(ui): migrate from AntDesign Blazor to BootstrapBlazor"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 迁移完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3