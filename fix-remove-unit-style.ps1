# ============================================================
# 去掉 Unit 概念 + 统一详情/编辑/角色/菜单表格样式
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

# ---------- 1. ModbusRuntimeManager：Server 直接使用 Service.DataPoints + Service.UnitId ----------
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
                    .Include(s => s.DataPoints)
                    .FirstOrDefaultAsync(s => s.Id == serviceId, ct);

                if (service == null)
                    throw new InvalidOperationException($"Service {serviceId} not found.");

                if (service.Role == ModbusRole.Server)
                {
                    if (service.TransportType != ModbusTransportType.Tcp)
                        throw new NotSupportedException("Server currently only supports TCP transport.");

                    // 去掉 Unit 管理后：直接使用 Service.UnitId 作为默认站号，Service.DataPoints 作为寄存器数据源
                    var defaultUnit = new ModbusUnit
                    {
                        UnitId = service.UnitId,
                        Description = service.Name,
                        DataPoints = service.DataPoints.ToList()
                    };

                    var endpoint = new ModbusServerEndpoint(service, new[] { defaultUnit }, _tagValueStore);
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

        public bool TryWriteServerHoldingRegister(Guid serviceId, byte unitId, ushort address, ushort value)
        {
            if (!_running.TryGetValue(serviceId, out var endpoint))
                return false;

            if (!(endpoint is ModbusServerEndpoint server))
                return false;

            return server.TryWriteHoldingRegister(unitId, address, value);
        }
    }
}
'@

# ---------- 2. DbInitializer：去掉 Unit 初始化 ----------
Write-File "ModbusPlatform.Infrastructure/Persistence/DbInitializer.cs" @'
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
            {
                db.RoleMenus.Add(new RoleMenu { RoleId = adminRole.Id, MenuId = menu.Id });
            }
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
'@

# ---------- 3. ServiceDetail.razor：去掉 Units，统一表格样式 ----------
Write-File "ModbusPlatform.Web/Pages/ServiceDetail.razor" @'
@page "/services/detail/{Id:guid}"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Collections.Generic
@using System.Linq
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Application.Interfaces
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject IModbusRuntimeManager RuntimeManager
@inject ITagValueStore TagStore
@inject NavigationManager Nav

<PageTitle>@(_service?.Name ?? "服务详情")</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <rect x="3" y="4" width="18" height="16" rx="2"/>
                        <line x1="3" y1="10" x2="21" y2="10"/>
                    </svg>
                </span>
                @(_service?.Name ?? "服务详情")
            </h5>
            @if (_service != null)
            {
                <span class="ref-tag @(_running ? "ref-tag-info" : "ref-tag-default")">
                    @(_running ? "运行中" : "已停止")
                </span>
            }
        </div>

        <div class="ref-toolbar-right">
            @if (_service != null)
            {
                @if (_running)
                {
                    <button class="ref-btn" @onclick="StopAsync">停止服务</button>
                }
                else
                {
                    <button class="ref-btn" @onclick="StartAsync">启动服务</button>
                }
                <a class="ref-btn" href="@($"/services/edit/{_service.Id}")">编辑服务</a>
            }
            <a class="ref-btn" href="/services">返回列表</a>
        </div>
    </div>

    @if (_service == null)
    {
        <div class="text-muted py-4 text-center">加载中...</div>
    }
    else
    {
        <div style="display:grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 12px; margin-bottom: 20px; padding: 14px 16px; background: #fafafa; border: 1px solid #f0f0f0; border-radius: 6px;">
            <div><span class="text-muted">角色：</span><strong>@_service.Role</strong></div>
            <div><span class="text-muted">传输方式：</span><strong>Modbus @_service.TransportType</strong></div>
            <div><span class="text-muted">站号(UnitId)：</span><strong>@_service.UnitId</strong></div>
            <div><span class="text-muted">端点：</span><strong>@FormatEndpoint(_service)</strong></div>
        </div>

        <div class="ref-toolbar" style="margin-top: 8px;">
            <div class="ref-toolbar-left">
                <h6 class="mb-0 fw-semibold">数据点列表</h6>
            </div>
        </div>

        <div class="ref-table-wrap">
            <table class="ref-table">
                <thead>
                    <tr>
                        <th style="width: 70px;">序号</th>
                        <th>名称</th>
                        <th>寄存器类型</th>
                        <th>地址</th>
                        <th>数据类型</th>
                        <th>当前值</th>
                        <th style="width: 230px;">操作</th>
                    </tr>
                </thead>
                <tbody>
                    @if (_service.DataPoints == null || !_service.DataPoints.Any())
                    {
                        <tr>
                            <td colspan="7" class="text-muted" style="padding: 28px;">暂无数据点，请在下方添加</td>
                        </tr>
                    }
                    else
                    {
                        var idx = 0;
                        foreach (var dp in _service.DataPoints.OrderBy(d => d.Address))
                        {
                            idx++;
                            <tr>
                                <td>@idx</td>
                                <td style="font-weight: 500;">@dp.Name</td>
                                <td>@dp.RegisterType</td>
                                <td>@dp.Address</td>
                                <td>@dp.DataType</td>
                                <td style="font-weight: 600; color: #1677ff;">@GetCurrentValue(dp)</td>
                                <td>
                                    <div class="ref-actions">
                                        @if (_service.Role == ModbusRole.Server
                                             && dp.RegisterType == ModbusRegisterType.HoldingRegister
                                             && (dp.DataType == ModbusDataType.UInt16 || dp.DataType == ModbusDataType.Int16))
                                        {
                                            <input type="number"
                                                   class="form-control form-control-sm"
                                                   style="width: 76px; height: 28px; padding: 2px 6px; font-size: 12px;"
                                                   value="@GetWriteInput(dp.Id)"
                                                   @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())" />
                                            <button class="ref-btn ref-btn-primary"
                                                    style="height: 28px; padding: 0 8px; font-size: 12px;"
                                                    @onclick="() => WriteAsync(dp)">写入</button>
                                        }
                                        <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteDataPointAsync(dp)">
                                            <svg class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                <polyline points="3 6 5 6 21 6"/>
                                                <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                                                <path d="M10 11v6"/><path d="M14 11v6"/>
                                                <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                                            </svg>
                                        </button>
                                    </div>
                                </td>
                            </tr>
                        }
                    }
                </tbody>
            </table>
        </div>

        <div style="margin-top: 20px; padding: 16px; background: #fafafa; border: 1px solid #f0f0f0; border-radius: 6px;">
            <div class="fw-semibold mb-2">添加数据点</div>
            <div class="row g-2 align-items-center">
                <div class="col-md-3">
                    <input class="form-control form-control-sm" placeholder="名称，如 HR-101" @bind="_newDpName" />
                </div>
                <div class="col-md-2">
                    <select class="form-select form-select-sm" @bind="_newDpRegisterType">
                        @foreach (ModbusRegisterType t in Enum.GetValues(typeof(ModbusRegisterType)))
                        {
                            <option value="@t">@t</option>
                        }
                    </select>
                </div>
                <div class="col-md-2">
                    <input type="number" class="form-control form-control-sm" placeholder="地址" @bind="_newDpAddress" />
                </div>
                <div class="col-md-2">
                    <select class="form-select form-select-sm" @bind="_newDpDataType">
                        @foreach (ModbusDataType t in Enum.GetValues(typeof(ModbusDataType)))
                        {
                            <option value="@t">@t</option>
                        }
                    </select>
                </div>
                <div class="col-md-2">
                    <button class="ref-btn ref-btn-primary w-100 justify-content-center" @onclick="AddDataPointAsync">+ 添加</button>
                </div>
            </div>
        </div>
    }
</div>

@code {
    [Parameter] public Guid Id { get; set; }

    private ModbusService _service;
    private bool _running;

    private string _newDpName;
    private ModbusRegisterType _newDpRegisterType = ModbusRegisterType.HoldingRegister;
    private ushort _newDpAddress;
    private ModbusDataType _newDpDataType = ModbusDataType.UInt16;

    private readonly Dictionary<Guid, string> _writeInputs = new Dictionary<Guid, string>();

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _service = await db.ModbusServices
            .Include(s => s.DataPoints)
            .AsSplitQuery()
            .FirstOrDefaultAsync(s => s.Id == Id);

        _running = RuntimeManager.IsRunning(Id);
    }

    private string FormatEndpoint(ModbusService s)
    {
        if (s.TransportType == ModbusTransportType.Rtu)
            return $"{s.SerialPortName ?? "?"} @ {s.BaudRate ?? 9600}";
        return $"{s.Host ?? "0.0.0.0"}:{s.Port ?? 502}";
    }

    private string GetCurrentValue(ModbusDataPoint dp)
    {
        if (TagStore.TryGet(dp.Id, out var v) && v != null)
            return v.ToString();
        return "(未采集)";
    }

    private string GetWriteInput(Guid dpId)
    {
        if (!_writeInputs.TryGetValue(dpId, out var v))
        {
            v = "0";
            _writeInputs[dpId] = v;
        }
        return v;
    }

    private void SetWriteInput(Guid dpId, string v)
    {
        _writeInputs[dpId] = v ?? "";
    }

    private async Task WriteAsync(ModbusDataPoint dp)
    {
        if (!ushort.TryParse(GetWriteInput(dp.Id), out var value))
            return;

        var ok = RuntimeManager.TryWriteServerHoldingRegister(Id, _service.UnitId, dp.Address, value);
        if (ok)
        {
            if (dp.DataType == ModbusDataType.UInt16)
                TagStore.Set(dp.Id, (double)value * dp.Scale + dp.Offset);
            else if (dp.DataType == ModbusDataType.Int16)
                TagStore.Set(dp.Id, (double)unchecked((short)value) * dp.Scale + dp.Offset);
        }
        else
        {
            System.Console.WriteLine("[ServiceDetail] 写入失败（服务未运行）");
        }

        await Task.CompletedTask;
        StateHasChanged();
    }

    private async Task StartAsync()
    {
        try { await RuntimeManager.StartAsync(Id); }
        catch (Exception ex) { System.Console.WriteLine($"Start failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task StopAsync()
    {
        try { await RuntimeManager.StopAsync(Id); }
        catch (Exception ex) { System.Console.WriteLine($"Stop failed: {ex.Message}"); }
        await ReloadAsync();
    }

    private async Task AddDataPointAsync()
    {
        if (string.IsNullOrWhiteSpace(_newDpName)) return;

        using var db = DbFactory.CreateDbContext();
        var dp = new ModbusDataPoint
        {
            ServiceId = Id,
            ModbusUnitId = null,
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

# ---------- 4. ServiceEdit.razor：统一样式 ----------
Write-File "ModbusPlatform.Web/Pages/ServiceEdit.razor" @'
@page "/services/edit"
@page "/services/edit/{Id:guid}"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using System
@using System.Threading.Tasks
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Domain.Enums
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory
@inject NavigationManager Nav

<PageTitle>@(_isNew ? "新建服务" : "编辑服务")</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">@(_isNew ? "新建 Modbus 服务" : "编辑 Modbus 服务")</h5>
        </div>
        <div class="ref-toolbar-right">
            <a class="ref-btn" href="/services">返回列表</a>
        </div>
    </div>

    @if (_service == null)
    {
        <div class="text-muted py-4 text-center">加载中...</div>
    }
    else
    {
        <div class="row g-3" style="max-width: 720px;">
            <div class="col-12">
                <label class="form-label">名称</label>
                <input class="form-control" @bind="_service.Name" />
            </div>
            <div class="col-12">
                <label class="form-label">描述</label>
                <input class="form-control" @bind="_service.Description" />
            </div>
            <div class="col-md-6">
                <label class="form-label">角色</label>
                <select class="form-select" @bind="_service.Role">
                    <option value="@ModbusRole.Server">Server（对外提供寄存器数据）</option>
                    <option value="@ModbusRole.Master">Master（主动采集外部设备）</option>
                </select>
            </div>
            <div class="col-md-6">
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
                <div class="col-md-6">
                    <label class="form-label">串口</label>
                    <input class="form-control" @bind="_service.SerialPortName" placeholder="COM1" />
                </div>
                <div class="col-md-6">
                    <label class="form-label">波特率</label>
                    <input type="number" class="form-control" @bind="_service.BaudRate" />
                </div>
                <div class="col-md-4">
                    <label class="form-label">数据位</label>
                    <input type="number" class="form-control" @bind="_service.DataBits" />
                </div>
                <div class="col-md-4">
                    <label class="form-label">校验</label>
                    <select class="form-select" @bind="_service.Parity">
                        <option value="@SerialParity.None">None</option>
                        <option value="@SerialParity.Odd">Odd</option>
                        <option value="@SerialParity.Even">Even</option>
                    </select>
                </div>
                <div class="col-md-4">
                    <label class="form-label">停止位</label>
                    <select class="form-select" @bind="_service.StopBits">
                        <option value="@SerialStopBits.One">1</option>
                        <option value="@SerialStopBits.Two">2</option>
                    </select>
                </div>
            }
            else
            {
                <div class="col-md-8">
                    <label class="form-label">Host</label>
                    <input class="form-control" @bind="_service.Host" placeholder="127.0.0.1" />
                </div>
                <div class="col-md-4">
                    <label class="form-label">Port</label>
                    <input type="number" class="form-control" @bind="_service.Port" />
                </div>
            }

            <div class="col-md-6">
                <label class="form-label">站号 / UnitId</label>
                <input type="number" class="form-control" @bind="_service.UnitId" />
            </div>

            @if (_service.Role == ModbusRole.Master)
            {
                <div class="col-md-6">
                    <label class="form-label">轮询周期 (ms)</label>
                    <input type="number" class="form-control" @bind="_service.PollingIntervalMs" />
                </div>
            }

            <div class="col-12">
                <div class="form-check">
                    <input type="checkbox" class="form-check-input" id="serviceEnabled" @bind="_service.Enabled" />
                    <label class="form-check-label" for="serviceEnabled">启用（启动时自动运行）</label>
                </div>
            </div>

            <div class="col-12 mt-4">
                <button class="ref-btn ref-btn-primary" @onclick="SaveAsync">保存</button>
                <button class="ref-btn ms-2" @onclick="Cancel">取消</button>
            </div>
        </div>
    }
</div>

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
            db.ModbusServices.Update(_service);
        else
        {
            _service.CreatedAt = DateTime.UtcNow;
            db.ModbusServices.Add(_service);
        }

        await db.SaveChangesAsync();
        Nav.NavigateTo($"/services/detail/{_service.Id}");
    }

    private void Cancel() => Nav.NavigateTo("/services");
}
'@

# ---------- 5. Roles.razor：统一 ref-table 样式 ----------
Write-File "ModbusPlatform.Web/Pages/SysManage/Roles.razor" @'
@page "/sys/roles"
@attribute [Microsoft.AspNetCore.Authorization.Authorize]
@using Microsoft.EntityFrameworkCore
@using ModbusPlatform.Domain.Entities
@using ModbusPlatform.Infrastructure.Persistence
@inject IDbContextFactory<AppDbContext> DbFactory

<PageTitle>角色管理</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>
                    </svg>
                </span>
                角色管理
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <button class="ref-btn ref-btn-primary" @onclick="OpenCreate">+ 新增</button>
        </div>
    </div>

    <div class="ref-table-wrap">
        <table class="ref-table">
            <thead>
                <tr>
                    <th style="width: 70px;">序号</th>
                    <th>角色名</th>
                    <th>描述</th>
                    <th>已分配菜单</th>
                    <th style="width: 120px;">操作</th>
                </tr>
            </thead>
            <tbody>
                @if (!_rows.Any())
                {
                    <tr><td colspan="5" class="text-muted" style="padding:32px;">暂无数据</td></tr>
                }
                else
                {
                    var idx = 0;
                    foreach (var row in _rows)
                    {
                        idx++;
                        <tr>
                            <td>@idx</td>
                            <td style="font-weight: 500;">@row.Name</td>
                            <td>@row.Description</td>
                            <td>@row.MenuNames</td>
                            <td>
                                <div class="ref-actions">
                                    <button class="ref-icon-btn" title="编辑" @onclick="() => OpenEdit(row)">
                                        <svg class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                            <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                        </svg>
                                    </button>
                                    <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteAsync(row)">
                                        <svg class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <polyline points="3 6 5 6 21 6"/>
                                            <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                                            <path d="M10 11v6"/><path d="M14 11v6"/>
                                            <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                                        </svg>
                                    </button>
                                </div>
                            </td>
                        </tr>
                    }
                }
            </tbody>
        </table>
    </div>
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
        if (isChecked) { if (!_model.MenuIds.Contains(menuId)) _model.MenuIds.Add(menuId); }
        else { _model.MenuIds.Remove(menuId); }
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

# ---------- 6. Menus.razor：统一 ref-table 样式 ----------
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

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <line x1="8" y1="6" x2="21" y2="6"/>
                        <line x1="8" y1="12" x2="21" y2="12"/>
                        <line x1="8" y1="18" x2="21" y2="18"/>
                        <line x1="3" y1="6" x2="3.01" y2="6"/>
                        <line x1="3" y1="12" x2="3.01" y2="12"/>
                        <line x1="3" y1="18" x2="3.01" y2="18"/>
                    </svg>
                </span>
                菜单管理
            </h5>
        </div>
        <div class="ref-toolbar-right">
            <button class="ref-btn ref-btn-primary" @onclick="OpenCreate">+ 新增</button>
        </div>
    </div>

    <div class="ref-table-wrap">
        <table class="ref-table">
            <thead>
                <tr>
                    <th style="width: 70px;">序号</th>
                    <th>名称</th>
                    <th>路径</th>
                    <th>图标</th>
                    <th>排序</th>
                    <th>可见</th>
                    <th style="width: 120px;">操作</th>
                </tr>
            </thead>
            <tbody>
                @if (!_rows.Any())
                {
                    <tr><td colspan="7" class="text-muted" style="padding:32px;">暂无数据</td></tr>
                }
                else
                {
                    var idx = 0;
                    foreach (var row in _rows)
                    {
                        idx++;
                        <tr>
                            <td>@idx</td>
                            <td style="font-weight: 500;">@row.IndentName</td>
                            <td>@row.Path</td>
                            <td>@row.Icon</td>
                            <td>@row.SortOrder</td>
                            <td>
                                @if (row.Visible)
                                {
                                    <span class="ref-tag ref-tag-info">是</span>
                                }
                                else
                                {
                                    <span class="ref-tag ref-tag-default">否</span>
                                }
                            </td>
                            <td>
                                <div class="ref-actions">
                                    <button class="ref-icon-btn" title="编辑" @onclick="() => OpenEdit(row)">
                                        <svg class="ref-icon-edit" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                            <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                        </svg>
                                    </button>
                                    <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteAsync(row)">
                                        <svg class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                            <polyline points="3 6 5 6 21 6"/>
                                            <path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/>
                                            <path d="M10 11v6"/><path d="M14 11v6"/>
                                            <path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/>
                                        </svg>
                                    </button>
                                </div>
                            </td>
                        </tr>
                    }
                }
            </tbody>
        </table>
    </div>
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

# ---------- 7. 清理并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 8. 提交推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "refactor(web): remove Unit management, bind server datapoints directly, and unify table styles"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3