# ============================================================
# 阶段 5 修复版：README 改用逐行数组写入，避免 here-string 冲突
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

# ---------- 1. IModbusRuntimeManager 接口 ----------
Write-File "ModbusPlatform.Application/Interfaces/IModbusRuntimeManager.cs" @'
using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;

namespace ModbusPlatform.Application.Interfaces
{
    public interface IModbusRuntimeManager
    {
        Task StartAsync(Guid serviceId, CancellationToken ct = default);
        Task StopAsync(Guid serviceId, CancellationToken ct = default);
        bool IsRunning(Guid serviceId);
        IReadOnlyCollection<Guid> RunningServices { get; }

        bool TryWriteServerHoldingRegister(Guid serviceId, byte unitId, ushort address, ushort value);
    }
}
'@

# ---------- 2. ModbusServerEndpoint 重写 ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusServerEndpoint.cs" @'
using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using NModbus;
using NModbus.Data;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public class ModbusServerEndpoint : IModbusEndpoint
    {
        private readonly ModbusService _service;
        private readonly IReadOnlyList<ModbusUnit> _units;
        private readonly ITagValueStore _tagStore;
        private readonly Dictionary<byte, DefaultSlaveDataStore> _stores = new Dictionary<byte, DefaultSlaveDataStore>();

        private TcpListener _listener;
        private IModbusSlaveNetwork _network;
        private CancellationTokenSource _cts;
        private Task _listenTask;
        private Task _syncTask;

        public ModbusServerEndpoint(ModbusService service, IReadOnlyList<ModbusUnit> units, ITagValueStore tagStore)
        {
            _service = service;
            _units = units;
            _tagStore = tagStore;
        }

        public Guid ServiceId => _service.Id;

        public void Start(CancellationToken ct = default)
        {
            var host = string.IsNullOrWhiteSpace(_service.Host) ? "0.0.0.0" : _service.Host;
            var port = _service.Port ?? 502;

            IPAddress ip;
            if (host == "0.0.0.0" || host == "*")
                ip = IPAddress.Any;
            else if (host == "localhost")
                ip = IPAddress.Loopback;
            else if (!IPAddress.TryParse(host, out ip))
                ip = IPAddress.Loopback;

            _listener = new TcpListener(ip, port);
            var factory = new ModbusFactory();
            _network = factory.CreateSlaveNetwork(_listener);

            _stores.Clear();
            foreach (var unit in _units)
            {
                var store = new DefaultSlaveDataStore();
                InitializeDataStore(store, unit.DataPoints);
                _stores[unit.UnitId] = store;

                var slave = factory.CreateSlave(unit.UnitId, store);
                _network.AddSlave(slave);
            }

            _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            _listenTask = _network.ListenAsync(_cts.Token);
            _syncTask = Task.Run(() => SyncLoopAsync(_cts.Token));

            Console.WriteLine($"[ModbusServer] Started '{_service.Name}' on {ip}:{port}, unitIds=[{string.Join(",", _units.Select(u => u.UnitId))}]");
        }

        private void InitializeDataStore(DefaultSlaveDataStore store, IEnumerable<ModbusDataPoint> dataPoints)
        {
            foreach (var dp in dataPoints)
            {
                try
                {
                    var len = dp.Length == 0 ? (ushort)1 : dp.Length;
                    switch (dp.RegisterType)
                    {
                        case ModbusRegisterType.HoldingRegister:
                            store.HoldingRegisters.WritePoints(dp.Address, new ushort[len]);
                            break;
                        case ModbusRegisterType.InputRegister:
                            store.InputRegisters.WritePoints(dp.Address, new ushort[len]);
                            break;
                        case ModbusRegisterType.Coil:
                            store.CoilDiscretes.WritePoints(dp.Address, new bool[len]);
                            break;
                        case ModbusRegisterType.DiscreteInput:
                            store.CoilInputs.WritePoints(dp.Address, new bool[len]);
                            break;
                    }
                }
                catch (Exception ex)
                {
                    Console.WriteLine($"[ModbusServer] init point '{dp.Name}' failed: {ex.Message}");
                }
            }
        }

        private async Task SyncLoopAsync(CancellationToken ct)
        {
            while (!ct.IsCancellationRequested)
            {
                try
                {
                    foreach (var unit in _units)
                    {
                        if (!_stores.TryGetValue(unit.UnitId, out var store)) continue;

                        foreach (var dp in unit.DataPoints)
                        {
                            var value = ReadCurrentValue(store, dp);
                            if (value != null)
                                _tagStore.Set(dp.Id, value);
                        }
                    }
                }
                catch (Exception ex)
                {
                    Console.WriteLine($"[ModbusServer] sync loop error: {ex.Message}");
                }

                try
                {
                    await Task.Delay(1000, ct);
                }
                catch (OperationCanceledException)
                {
                    break;
                }
            }
        }

        private object ReadCurrentValue(DefaultSlaveDataStore store, ModbusDataPoint dp)
        {
            try
            {
                var len = dp.Length == 0 ? (ushort)1 : dp.Length;

                switch (dp.RegisterType)
                {
                    case ModbusRegisterType.HoldingRegister:
                    {
                        var regs = store.HoldingRegisters.ReadPoints(dp.Address, len);
                        return ModbusValueConverter.Convert(regs, dp);
                    }
                    case ModbusRegisterType.InputRegister:
                    {
                        var regs = store.InputRegisters.ReadPoints(dp.Address, len);
                        return ModbusValueConverter.Convert(regs, dp);
                    }
                    case ModbusRegisterType.Coil:
                    {
                        var coils = store.CoilDiscretes.ReadPoints(dp.Address, len);
                        return coils != null && coils.Length > 0 ? coils[0] : (object)null;
                    }
                    case ModbusRegisterType.DiscreteInput:
                    {
                        var inputs = store.CoilInputs.ReadPoints(dp.Address, len);
                        return inputs != null && inputs.Length > 0 ? inputs[0] : (object)null;
                    }
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[ModbusServer] read point '{dp.Name}' failed: {ex.Message}");
            }
            return null;
        }

        public bool TryWriteHoldingRegister(byte unitId, ushort address, ushort value)
        {
            if (!_stores.TryGetValue(unitId, out var store))
                return false;

            try
            {
                store.HoldingRegisters.WritePoints(address, new[] { value });
                return true;
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[ModbusServer] write failed: {ex.Message}");
                return false;
            }
        }

        public async Task StopAsync()
        {
            try { _cts?.Cancel(); } catch { }

            if (_listenTask != null)
                await Task.WhenAny(_listenTask, Task.Delay(2000));

            if (_syncTask != null)
                await Task.WhenAny(_syncTask, Task.Delay(1000));

            try { _listener?.Stop(); } catch { }
            try { _cts?.Dispose(); } catch { }
        }
    }
}
'@

# ---------- 3. ModbusRuntimeManager 重写 ----------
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

                    var endpoint = new ModbusServerEndpoint(service, units, _tagValueStore);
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

# ---------- 4. ServiceDetail.razor 重写 ----------
Write-File "ModbusPlatform.Web/Pages/ServiceDetail.razor" @'
@page "/services/detail/{Id:guid}"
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
                        <th>当前值</th>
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
                            <td>@GetCurrentValue(dp)</td>
                            <td>
                                @if (dp.RegisterType == ModbusRegisterType.HoldingRegister
                                     && (dp.DataType == ModbusDataType.UInt16 || dp.DataType == ModbusDataType.Int16))
                                {
                                    <div class="d-flex gap-1">
                                        <input type="number" class="form-control form-control-sm"
                                               style="width: 90px"
                                               value="@GetWriteInput(dp.Id)"
                                               @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())" />
                                        <button class="btn btn-sm btn-outline-primary"
                                                @onclick="() => WriteAsync(dp, unit.UnitId)">写入</button>
                                    </div>
                                }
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
                    <th>当前值</th>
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
                        <td>@GetCurrentValue(dp)</td>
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

    private readonly Dictionary<Guid, string> _writeInputs = new Dictionary<Guid, string>();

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

    private async Task WriteAsync(ModbusDataPoint dp, byte unitId)
    {
        if (!ushort.TryParse(GetWriteInput(dp.Id), out var value))
            return;

        var ok = RuntimeManager.TryWriteServerHoldingRegister(Id, unitId, dp.Address, value);
        if (ok)
        {
            if (dp.DataType == ModbusDataType.UInt16)
            {
                TagStore.Set(dp.Id, (double)value * dp.Scale + dp.Offset);
            }
            else if (dp.DataType == ModbusDataType.Int16)
            {
                TagStore.Set(dp.Id, (double)unchecked((short)value) * dp.Scale + dp.Offset);
            }
        }
        else
        {
            Console.WriteLine("[ServiceDetail] 写入失败（服务未运行或 UnitId 不匹配）");
        }

        StateHasChanged();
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

# ---------- 5. README.md：逐行数组写入，避免 here-string 冲突 ----------
$readmeLines = @(
'# ModbusPlatform',
'',
'基于 .NET 5.0 的 Modbus 服务与主站一体化管理平台，Blazor Server 后台管理界面。',
'',
'## 功能',
'',
'- 多 Server / 多 Master 并存，独立启停',
'- 传输方式可配置：TCP（Server 和 Master）、RTU（仅 Master）',
'- 每个 Server 可配置多个 UnitId，每个 UnitId 下挂载独立数据点',
'- 支持 HoldingRegister / InputRegister / Coil / DiscreteInput',
'- 支持 Bool / UInt16 / Int16 / UInt32 / Int32 / Float / Double',
'- 字节序、Scale、Offset 可配',
'- Master 自动轮询，断线重连',
'- 实时监控每 500ms 刷新',
'- Server 端可写入测试值便于端到端验证',
'',
'## 技术栈',
'',
'- .NET 5.0',
'- ASP.NET Core Blazor Server',
'- Entity Framework Core 5 + SQLite',
'- NModbus 3.0.81 + NModbus.Serial',
'',
'## 目录结构',
'',
'    ModbusPlatform.Domain/          领域实体与枚举',
'    ModbusPlatform.Application/     应用层接口',
'    ModbusPlatform.Infrastructure/  Modbus 运行时引擎与持久化',
'    ModbusPlatform.Web/             Blazor Server 后台',
'',
'## 启动',
'',
'    dotnet run --project ModbusPlatform.Web',
'',
'访问 https://localhost:5001，首次启动自动创建 Demo-Server-TCP 和 Demo-Master-TCP。',
'',
'## 端到端验证',
'',
'1. 打开 /services，确认 Demo-Server-TCP 和 Demo-Master-TCP 均为运行中',
'2. 打开 /monitor，看到 Server 的 HR-100 和 Master 的 Master-HR-100 均为 0',
'3. 进入 Demo-Server-TCP 详情页，在 HR-100 输入 123 并点击写入',
'4. 回到 /monitor，两者均变为 123',
'',
'## 已知限制',
'',
'- Server 目前仅支持 TCP 传输；Master 支持 TCP 和 RTU',
'- RTU Over TCP / UDP 传输已建模但未实现运行时',
'- Server 写入测试仅支持 HoldingRegister 的 UInt16 / Int16',
'- 无用户认证与权限控制，仅供局域网内使用',
'- 历史数据未持久化，TagStore 仅保存在内存中'
)

Set-Content -Path "README.md" -Value $readmeLines -Encoding UTF8
Write-Host "README.md 已写入" -ForegroundColor Green

# ---------- 6. 构建校验 ----------
Write-Host ">>> 构建阶段 5..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 7. 提交并推送 ----------
Write-Host ">>> 提交并推送阶段 5..." -ForegroundColor Cyan
git add .
git commit -m "feat: sync server values to tag store, add write test UI, and add README"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 阶段 5 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 8