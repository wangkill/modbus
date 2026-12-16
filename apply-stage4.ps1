# ============================================================
# 阶段 4 一键脚本：Blazor 后台管理页面 + 实时监控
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

# ---------- 1. 重写 ModbusRuntimeManager：改用 IDbContextFactory ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusRuntimeManager.cs" @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using ModbusPlatform.Infrastructure.Persistence;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public class ModbusRuntimeManager : IModbusRuntimeManager
    {
        private readonly IDbContextFactory<AppDbContext> _dbFactory;
        private readonly ITagValueStore _tagValueStore;

        private readonly ConcurrentDictionary<Guid, IModbusEndpoint> _running =
            new ConcurrentDictionary<Guid, IModbusEndpoint>();

        private readonly SemaphoreSlim _lock = new SemaphoreSlim(1, 1);

        public ModbusRuntimeManager(IDbContextFactory<AppDbContext> dbFactory, ITagValueStore tagValueStore)
        {
            _dbFactory = dbFactory;
            _tagValueStore = tagValueStore;
        }

        public async Task StartAsync(Guid serviceId, CancellationToken ct = default)
        {
            await _lock.WaitAsync(ct);
            try
            {
                if (_running.ContainsKey(serviceId)) return;

                using var db = _dbFactory.CreateDbContext();

                var service = await db.ModbusServices
                    .Include(s => s.Units).ThenInclude(u => u.DataPoints)
                    .Include(s => s.DataPoints)
                    .FirstOrDefaultAsync(s => s.Id == serviceId, ct);

                if (service == null)
                    throw new InvalidOperationException($"Service {serviceId} not found.");

                if (service.Role == ModbusRole.Server)
                {
                    if (service.TransportType != ModbusTransportType.Tcp)
                        throw new NotSupportedException("Server currently only supports TCP transport.");

                    var units = service.Units.ToList();
                    if (units.Count == 0)
                    {
                        units.Add(new ModbusUnit
                        {
                            UnitId = service.UnitId,
                            Description = "Auto-created default unit"
                        });
                    }

                    var endpoint = new ModbusServerEndpoint(service, units);
                    endpoint.Start(ct);
                    _running[serviceId] = endpoint;
                }
                else if (service.Role == ModbusRole.Master)
                {
                    if (service.TransportType != ModbusTransportType.Tcp &&
                        service.TransportType != ModbusTransportType.Rtu)
                    {
                        throw new NotSupportedException(
                            "Master currently only supports TCP and RTU transport.");
                    }

                    var endpoint = new ModbusMasterEndpoint(
                        service,
                        service.DataPoints.ToList(),
                        _tagValueStore);

                    endpoint.Start(ct);
                    _running[serviceId] = endpoint;
                }
                else
                {
                    throw new NotSupportedException($"Unsupported role: {service.Role}");
                }
            }
            finally
            {
                _lock.Release();
            }
        }

        public async Task StopAsync(Guid serviceId, CancellationToken ct = default)
        {
            await _lock.WaitAsync(ct);
            try
            {
                if (_running.TryRemove(serviceId, out var endpoint))
                {
                    await endpoint.StopAsync();
                    Console.WriteLine($"[ModbusRuntime] Stopped service {serviceId}");
                }
            }
            finally
            {
                _lock.Release();
            }
        }

        public bool IsRunning(Guid serviceId) => _running.ContainsKey(serviceId);

        public IReadOnlyCollection<Guid> RunningServices => _running.Keys.ToList();
    }
}
'@

# ---------- 2. 重写 Startup：用 AddDbContextFactory ----------
Write-File "ModbusPlatform.Web/Startup.cs" @'
using System;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using ModbusPlatform.Infrastructure.Modbus;
using ModbusPlatform.Infrastructure.Persistence;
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

            app.UseEndpoints(endpoints =>
            {
                endpoints.MapBlazorHub();
                endpoints.MapFallbackToPage("/_Host");
            });

            var dbFactory = app.ApplicationServices.GetRequiredService<IDbContextFactory<AppDbContext>>();
            using (var db = dbFactory.CreateDbContext())
            {
                SeedData(db);
            }

            _ = Task.Run(async () => await AutoStartServicesAsync(app.ApplicationServices));
        }

        private static void SeedData(AppDbContext db)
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

# ---------- 3. NavMenu ----------
Write-File "ModbusPlatform.Web/Shared/NavMenu.razor" @'
<div class="top-row pl-4 navbar navbar-dark">
    <a class="navbar-brand" href="">Modbus 平台</a>
    <button class="navbar-toggler" @onclick="ToggleNavMenu">
        <span class="navbar-toggler-icon"></span>
    </button>
</div>

<div class="@NavMenuCssClass" @onclick="ToggleNavMenu">
    <ul class="nav flex-column">
        <li class="nav-item px-3">
            <NavLink class="nav-link" href="" Match="NavLinkMatch.All">
                <span class="oi oi-home" aria-hidden="true"></span> 首页
            </NavLink>
        </li>
        <li class="nav-item px-3">
            <NavLink class="nav-link" href="services" Match="NavLinkMatch.Prefix">
                <span class="oi oi-list-rich" aria-hidden="true"></span> 服务管理
            </NavLink>
        </li>
        <li class="nav-item px-3">
            <NavLink class="nav-link" href="monitor" Match="NavLinkMatch.Prefix">
                <span class="oi oi-monitor" aria-hidden="true"></span> 实时监控
            </NavLink>
        </li>
    </ul>
</div>

@code {
    private bool collapseNavMenu = true;

    private string NavMenuCssClass => collapseNavMenu ? "collapse" : null;

    private void ToggleNavMenu()
    {
        collapseNavMenu = !collapseNavMenu;
    }
}
'@

# ---------- 4. 服务列表页 ----------
Write-File "ModbusPlatform.Web/Pages/Services.razor" @'
@page "/services"
@using System.Linq
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject NavigationManager Nav

<PageTitle>Modbus 服务列表</PageTitle>

<h1>Modbus 服务列表</h1>

<p>
    <a class="btn btn-primary" href="/services/edit">+ 新建服务</a>
</p>

@if (_services == null)
{
    <p><em>加载中...</em></p>
}
else if (!_services.Any())
{
    <p>暂无服务。</p>
}
else
{
    <table class="table">
        <thead>
            <tr>
                <th>名称</th>
                <th>角色</th>
                <th>传输</th>
                <th>端点</th>
                <th>状态</th>
                <th>操作</th>
            </tr>
        </thead>
        <tbody>
            @foreach (var s in _services)
            {
                var running = RuntimeManager.IsRunning(s.Id);
                <tr>
                    <td>@s.Name</td>
                    <td>@s.Role</td>
                    <td>@s.TransportType</td>
                    <td>@FormatEndpoint(s)</td>
                    <td>
                        @if (running)
                        {
                            <span class="badge bg-success">运行中</span>
                        }
                        else
                        {
                            <span class="badge bg-secondary">已停止</span>
                        }
                    </td>
                    <td>
                        <a class="btn btn-sm btn-outline-primary" href="@($"/services/detail/{s.Id}")">详情</a>
                        <a class="btn btn-sm btn-outline-secondary" href="@($"/services/edit/{s.Id}")">编辑</a>
                        @if (running)
                        {
                            <button class="btn btn-sm btn-outline-danger" @onclick="() => StopAsync(s.Id)">停止</button>
                        }
                        else
                        {
                            <button class="btn btn-sm btn-outline-success" @onclick="() => StartAsync(s.Id)">启动</button>
                        }
                        <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteAsync(s.Id)">删除</button>
                    </td>
                </tr>
            }
        </tbody>
    </table>
}

@code {
    private List<ModbusService> _services;

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _services = await db.ModbusServices.OrderBy(s => s.Name).ToListAsync();
    }

    private string FormatEndpoint(ModbusService s)
    {
        if (s.TransportType == ModbusTransportType.Rtu)
        {
            return $"{s.SerialPortName ?? "?"} @ {s.BaudRate ?? 9600}";
        }
        return $"{s.Host ?? "0.0.0.0"}:{s.Port ?? 502}";
    }

    private async Task StartAsync(Guid id)
    {
        try
        {
            await RuntimeManager.StartAsync(id);
        }
        catch (Exception ex)
        {
            Console.WriteLine($"Start failed: {ex.Message}");
        }
        StateHasChanged();
    }

    private async Task StopAsync(Guid id)
    {
        try
        {
            await RuntimeManager.StopAsync(id);
        }
        catch (Exception ex)
        {
            Console.WriteLine($"Stop failed: {ex.Message}");
        }
        StateHasChanged();
    }

    private async Task DeleteAsync(Guid id)
    {
        if (RuntimeManager.IsRunning(id))
        {
            await RuntimeManager.StopAsync(id);
        }

        using var db = DbFactory.CreateDbContext();
        var s = await db.ModbusServices.FirstOrDefaultAsync(x => x.Id == id);
        if (s != null)
        {
            db.ModbusServices.Remove(s);
            await db.SaveChangesAsync();
        }
        await ReloadAsync();
    }
}
'@

# ---------- 5. 服务编辑页 ----------
Write-File "ModbusPlatform.Web/Pages/ServiceEdit.razor" @'
@page "/services/edit"
@page "/services/edit/{Id:guid}"
@using System
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject NavigationManager Nav

<PageTitle>@(_isNew ? "新建服务" : "编辑服务")</PageTitle>

<h1>@(_isNew ? "新建服务" : "编辑服务")</h1>

@if (_service == null)
{
    <p><em>加载中...</em></p>
}
else
{
    <div class="mb-3">
        <label class="form-label">名称</label>
        <input class="form-control" @bind="_service.Name" />
    </div>
    <div class="mb-3">
        <label class="form-label">描述</label>
        <input class="form-control" @bind="_service.Description" />
    </div>
    <div class="mb-3">
        <label class="form-label">角色</label>
        <select class="form-select" @bind="_service.Role">
            <option value="@ModbusRole.Server">Server（对外提供服务）</option>
            <option value="@ModbusRole.Master">Master（主动采集）</option>
        </select>
    </div>
    <div class="mb-3">
        <label class="form-label">传输方式</label>
        <select class="form-select" @bind="_service.TransportType">
            <option value="@ModbusTransportType.Tcp">TCP</option>
            @if (_service.Role == ModbusRole.Master)
            {
                <option value="@ModbusTransportType.Rtu">RTU（串口）</option>
            }
        </select>
    </div>

    @if (_service.TransportType == ModbusTransportType.Rtu)
    {
        <div class="mb-3">
            <label class="form-label">串口</label>
            <input class="form-control" @bind="_service.SerialPortName" placeholder="COM1" />
        </div>
        <div class="mb-3">
            <label class="form-label">波特率</label>
            <input type="number" class="form-control" @bind="_service.BaudRate" />
        </div>
        <div class="mb-3">
            <label class="form-label">数据位</label>
            <input type="number" class="form-control" @bind="_service.DataBits" />
        </div>
        <div class="mb-3">
            <label class="form-label">校验</label>
            <select class="form-select" @bind="_service.Parity">
                <option value="@SerialParity.None">None</option>
                <option value="@SerialParity.Odd">Odd</option>
                <option value="@SerialParity.Even">Even</option>
            </select>
        </div>
        <div class="mb-3">
            <label class="form-label">停止位</label>
            <select class="form-select" @bind="_service.StopBits">
                <option value="@SerialStopBits.One">1</option>
                <option value="@SerialStopBits.Two">2</option>
            </select>
        </div>
    }
    else
    {
        <div class="mb-3">
            <label class="form-label">Host</label>
            <input class="form-control" @bind="_service.Host" placeholder="127.0.0.1" />
        </div>
        <div class="mb-3">
            <label class="form-label">Port</label>
            <input type="number" class="form-control" @bind="_service.Port" />
        </div>
    }

    <div class="mb-3">
        <label class="form-label">默认 UnitId / 目标站号</label>
        <input type="number" class="form-control" @bind="_service.UnitId" />
    </div>

    @if (_service.Role == ModbusRole.Master)
    {
        <div class="mb-3">
            <label class="form-label">轮询周期 (ms)</label>
            <input type="number" class="form-control" @bind="_service.PollingIntervalMs" />
        </div>
    }

    <div class="mb-3 form-check">
        <input type="checkbox" class="form-check-input" @bind="_service.Enabled" />
        <label class="form-check-label">启用（程序启动时自动运行）</label>
    </div>

    <button class="btn btn-primary" @onclick="SaveAsync">保存</button>
    <button class="btn btn-secondary" @onclick="Cancel">取消</button>
}

@code {
    [Parameter] public Guid? Id { get; set; }

    private ModbusService _service;
    private bool _isNew => !Id.HasValue;

    protected override async Task OnInitializedAsync()
    {
        using var db = DbFactory.CreateDbContext();

        if (Id.HasValue)
        {
            _service = await db.ModbusServices.FirstOrDefaultAsync(s => s.Id == Id.Value);
            if (_service == null)
            {
                Nav.NavigateTo("/services");
                return;
            }
        }
        else
        {
            _service = new ModbusService
            {
                Name = "New Service",
                Role = ModbusRole.Master,
                TransportType = ModbusTransportType.Tcp,
                Host = "127.0.0.1",
                Port = 502,
                UnitId = 1,
                PollingIntervalMs = 1000,
                Enabled = true
            };
        }
    }

    private async Task SaveAsync()
    {
        using var db = DbFactory.CreateDbContext();

        _service.UpdatedAt = DateTime.UtcNow;

        if (Id.HasValue)
        {
            db.ModbusServices.Update(_service);
        }
        else
        {
            _service.CreatedAt = DateTime.UtcNow;
            db.ModbusServices.Add(_service);
        }
        await db.SaveChangesAsync();

        Nav.NavigateTo($"/services/detail/{_service.Id}");
    }

    private void Cancel()
    {
        Nav.NavigateTo("/services");
    }
}
'@

# ---------- 6. 服务详情页 ----------
Write-File "ModbusPlatform.Web/Pages/ServiceDetail.razor" @'
@page "/services/detail/{Id:guid}"
@using System
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject NavigationManager Nav

<PageTitle>@(_service?.Name ?? "服务详情")</PageTitle>

@if (_service == null)
{
    <p><em>加载中...</em></p>
}
else
{
    <h1>@_service.Name</h1>
    <p>@_service.Description</p>

    <div class="mb-3">
        <strong>角色：</strong>@_service.Role
        &nbsp;|&nbsp;
        <strong>传输：</strong>@_service.TransportType
        &nbsp;|&nbsp;
        <strong>状态：</strong>
        @if (_running)
        {
            <span class="badge bg-success">运行中</span>
        }
        else
        {
            <span class="badge bg-secondary">已停止</span>
        }
    </div>

    @if (_running)
    {
        <button class="btn btn-danger" @onclick="StopAsync">停止</button>
    }
    else
    {
        <button class="btn btn-success" @onclick="StartAsync">启动</button>
    }
    <a class="btn btn-secondary" href="@($"/services/edit/{_service.Id}")">编辑服务</a>
    <a class="btn btn-outline-secondary" href="/services">返回列表</a>

    <hr />

    @if (_service.Role == ModbusRole.Server)
    {
        <h3>Units</h3>
        @if (!_service.Units.Any())
        {
            <p><em>尚未添加 Unit。</em></p>
        }
        <table class="table">
            <thead>
                <tr><th>UnitId</th><th>描述</th><th></th></tr>
            </thead>
            <tbody>
                @foreach (var u in _service.Units)
                {
                    <tr>
                        <td>@u.UnitId</td>
                        <td>@u.Description</td>
                        <td>
                            <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteUnitAsync(u)">删除</button>
                        </td>
                    </tr>
                }
            </tbody>
        </table>

        <div class="row mb-3 g-2">
            <div class="col">
                <input type="number" class="form-control" placeholder="UnitId (1-247)" @bind="_newUnitId" />
            </div>
            <div class="col">
                <input type="text" class="form-control" placeholder="描述" @bind="_newUnitDesc" />
            </div>
            <div class="col-auto">
                <button class="btn btn-primary" @onclick="AddUnitAsync">添加 Unit</button>
            </div>
        </div>

        <h3>数据点（按 Unit 分组）</h3>
        @foreach (var unit in _service.Units)
        {
            <h4>Unit @unit.UnitId @(string.IsNullOrWhiteSpace(unit.Description) ? "" : $"- {unit.Description}")</h4>
            <table class="table">
                <thead>
                    <tr>
                        <th>名称</th>
                        <th>寄存器类型</th>
                        <th>地址</th>
                        <th>数据类型</th>
                        <th>操作</th>
                    </tr>
                </thead>
                <tbody>
                    @foreach (var dp in unit.DataPoints)
                    {
                        <tr>
                            <td>@dp.Name</td>
                            <td>@dp.RegisterType</td>
                            <td>@dp.Address</td>
                            <td>@dp.DataType</td>
                            <td>
                                <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteDataPointAsync(dp)">删除</button>
                            </td>
                        </tr>
                    }
                </tbody>
            </table>
        }
    }
    else
    {
        <h3>数据点</h3>
        <table class="table">
            <thead>
                <tr>
                    <th>名称</th>
                    <th>寄存器类型</th>
                    <th>地址</th>
                    <th>数据类型</th>
                    <th>操作</th>
                </tr>
            </thead>
            <tbody>
                @foreach (var dp in _service.DataPoints.Where(d => d.ModbusUnitId == null))
                {
                    <tr>
                        <td>@dp.Name</td>
                        <td>@dp.RegisterType</td>
                        <td>@dp.Address</td>
                        <td>@dp.DataType</td>
                        <td>
                            <button class="btn btn-sm btn-outline-danger" @onclick="() => DeleteDataPointAsync(dp)">删除</button>
                        </td>
                    </tr>
                }
            </tbody>
        </table>
    }

    <h3>添加数据点</h3>
    @if (_service.Role == ModbusRole.Server && _service.Units.Any())
    {
        <div class="mb-2">
            <label class="form-label">目标 Unit：</label>
            <select class="form-select" @bind="_selectedUnitId">
                <option value="">-- 请选择 Unit --</option>
                @foreach (var u in _service.Units)
                {
                    <option value="@u.Id">Unit @u.UnitId @u.Description</option>
                }
            </select>
        </div>
    }
    <div class="row mb-3 g-2">
        <div class="col">
            <input type="text" class="form-control" placeholder="名称" @bind="_newDpName" />
        </div>
        <div class="col">
            <select class="form-select" @bind="_newDpRegisterType">
                @foreach (ModbusRegisterType t in Enum.GetValues(typeof(ModbusRegisterType)))
                {
                    <option value="@t">@t</option>
                }
            </select>
        </div>
        <div class="col">
            <input type="number" class="form-control" placeholder="地址" @bind="_newDpAddress" />
        </div>
        <div class="col">
            <select class="form-select" @bind="_newDpDataType">
                @foreach (ModbusDataType t in Enum.GetValues(typeof(ModbusDataType)))
                {
                    <option value="@t">@t</option>
                }
            </select>
        </div>
        <div class="col-auto">
            <button class="btn btn-primary" @onclick="AddDataPointAsync">添加</button>
        </div>
    </div>
}

@code {
    [Parameter] public Guid Id { get; set; }

    private ModbusService _service;
    private bool _running;

    private byte _newUnitId = 1;
    private string _newUnitDesc;

    private string _newDpName;
    private ModbusRegisterType _newDpRegisterType = ModbusRegisterType.HoldingRegister;
    private ushort _newDpAddress;
    private ModbusDataType _newDpDataType = ModbusDataType.UInt16;
    private string _selectedUnitId;

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _service = await db.ModbusServices
            .Include(s => s.Units).ThenInclude(u => u.DataPoints)
            .Include(s => s.DataPoints)
            .AsSplitQuery()
            .FirstOrDefaultAsync(s => s.Id == Id);

        _running = RuntimeManager.IsRunning(Id);
    }

    private async Task StartAsync()
    {
        try { await RuntimeManager.StartAsync(Id); }
        catch (Exception ex) { Console.WriteLine($"Start failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task StopAsync()
    {
        try { await RuntimeManager.StopAsync(Id); }
        catch (Exception ex) { Console.WriteLine($"Stop failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task AddUnitAsync()
    {
        if (_service == null) return;

        using var db = DbFactory.CreateDbContext();
        var unit = new ModbusUnit
        {
            ServiceId = Id,
            UnitId = _newUnitId,
            Description = _newUnitDesc
        };
        db.ModbusUnits.Add(unit);
        await db.SaveChangesAsync();

        _newUnitId = 1;
        _newUnitDesc = null;
        await ReloadAsync();
    }

    private async Task DeleteUnitAsync(ModbusUnit u)
    {
        using var db = DbFactory.CreateDbContext();
        var unit = await db.ModbusUnits.FirstOrDefaultAsync(x => x.Id == u.Id);
        if (unit != null)
        {
            db.ModbusUnits.Remove(unit);
            await db.SaveChangesAsync();
        }
        await ReloadAsync();
    }

    private async Task AddDataPointAsync()
    {
        if (string.IsNullOrWhiteSpace(_newDpName)) return;

        if (_service.Role == ModbusRole.Server && string.IsNullOrWhiteSpace(_selectedUnitId))
            return;

        using var db = DbFactory.CreateDbContext();
        var dp = new ModbusDataPoint
        {
            ServiceId = Id,
            ModbusUnitId = string.IsNullOrWhiteSpace(_selectedUnitId) ? (Guid?)null : Guid.Parse(_selectedUnitId),
            Name = _newDpName,
            RegisterType = _newDpRegisterType,
            Address = _newDpAddress,
            Length = 1,
            DataType = _newDpDataType,
            Scale = 1,
            Offset = 0
        };

        db.ModbusDataPoints.Add(dp);
        await db.SaveChangesAsync();

        _newDpName = null;
        _newDpAddress = 0;
        await ReloadAsync();
    }

    private async Task DeleteDataPointAsync(ModbusDataPoint dp)
    {
        using var db = DbFactory.CreateDbContext();
        var d = await db.ModbusDataPoints.FirstOrDefaultAsync(x => x.Id == dp.Id);
        if (d != null)
        {
            db.ModbusDataPoints.Remove(d);
            await db.SaveChangesAsync();
        }
        await ReloadAsync();
    }
}
'@

# ---------- 7. 实时监控页 ----------
Write-File "ModbusPlatform.Web/Pages/Monitor.razor" @'
@page "/monitor"
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject ITagValueStore TagStore
@inject IModbusRuntimeManager RuntimeManager
@implements IDisposable

<PageTitle>实时监控</PageTitle>

<h1>实时监控</h1>

<p>
    <button class="btn btn-sm btn-outline-secondary" @onclick="ReloadMetaAsync">重新加载元数据</button>
</p>

<table class="table table-striped">
    <thead>
        <tr>
            <th>服务</th>
            <th>角色</th>
            <th>运行状态</th>
            <th>数据点</th>
            <th>地址</th>
            <th>类型</th>
            <th>当前值</th>
            <th>更新时间</th>
        </tr>
    </thead>
    <tbody>
        @foreach (var item in _items)
        {
            <tr>
                <td>@item.ServiceName</td>
                <td>@item.Role</td>
                <td>
                    @if (item.IsRunning)
                    {
                        <span class="badge bg-success">运行中</span>
                    }
                    else
                    {
                        <span class="badge bg-secondary">已停止</span>
                    }
                </td>
                <td>@item.DataPointName</td>
                <td>@item.Address</td>
                <td>@item.DataType</td>
                <td>@item.Value</td>
                <td>@item.Timestamp?.ToString("HH:mm:ss.fff")</td>
            </tr>
        }
    </tbody>
</table>

@code {
    private List<MonitorItem> _items = new();
    private Timer _timer;

    protected override async Task OnInitializedAsync()
    {
        await ReloadMetaAsync();
        RefreshValues();

        _timer = new Timer(_ => InvokeAsync(() =>
        {
            RefreshValues();
            StateHasChanged();
        }), null, 500, 500);
    }

    private async Task ReloadMetaAsync()
    {
        using var db = DbFactory.CreateDbContext();
        var services = await db.ModbusServices
            .Include(s => s.DataPoints)
            .OrderBy(s => s.Name)
            .ToListAsync();

        _items = services.SelectMany(s => s.DataPoints.Select(dp => new MonitorItem
        {
            ServiceId = s.Id,
            ServiceName = s.Name,
            Role = s.Role,
            DataPointId = dp.Id,
            DataPointName = dp.Name,
            Address = dp.Address,
            DataType = dp.DataType,
            IsRunning = RuntimeManager.IsRunning(s.Id)
        })).ToList();

        RefreshValues();
    }

    private void RefreshValues()
    {
        foreach (var item in _items)
        {
            if (TagStore.TryGet(item.DataPointId, out var v) && v != null)
            {
                item.Value = v.ToString();
                item.Timestamp = DateTime.Now;
            }
            item.IsRunning = RuntimeManager.IsRunning(item.ServiceId);
        }
    }

    public void Dispose()
    {
        _timer?.Dispose();
    }

    public class MonitorItem
    {
        public Guid ServiceId { get; set; }
        public string ServiceName { get; set; }
        public ModbusRole Role { get; set; }
        public Guid DataPointId { get; set; }
        public string DataPointName { get; set; }
        public ushort Address { get; set; }
        public ModbusDataType DataType { get; set; }
        public string Value { get; set; } = "(未采集)";
        public DateTime? Timestamp { get; set; }
        public bool IsRunning { get; set; }
    }
}
'@

# ---------- 8. 构建校验 ----------
Write-Host ">>> 构建阶段 4..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 9. 提交并推送 ----------
Write-Host ">>> 提交并推送阶段 4..." -ForegroundColor Cyan
git add .
git commit -m "feat(web): add Blazor management pages and real-time monitor"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 阶段 4 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 5