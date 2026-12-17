# ============================================================
# 支持 Bool 写入 + 运行中新增点位自动生效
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

# ---------- 1. ModbusValueConverter：支持 Bool ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusValueConverter.cs" @'
using System;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public static class ModbusValueConverter
    {
        public static object Convert(ushort[] registers, ModbusDataPoint dp)
        {
            if (registers == null || registers.Length == 0) return null;

            switch (dp.DataType)
            {
                case ModbusDataType.Bool:
                    return registers[0] != 0;

                case ModbusDataType.UInt16:
                    return ApplyScale(ReadUInt16(registers[0], dp.ByteOrder), dp);

                case ModbusDataType.Int16:
                    return ApplyScale(unchecked((short)ReadUInt16(registers[0], dp.ByteOrder)), dp);

                case ModbusDataType.UInt32:
                    return ApplyScale(ReadUInt32(registers, 0, dp.ByteOrder), dp);

                case ModbusDataType.Int32:
                    return ApplyScale(unchecked((int)ReadUInt32(registers, 0, dp.ByteOrder)), dp);

                case ModbusDataType.Float:
                    return ApplyScale(
                        BitConverter.Int32BitsToSingle(unchecked((int)ReadUInt32(registers, 0, dp.ByteOrder))),
                        dp);

                case ModbusDataType.Double:
                    return ApplyScale(ReadDouble(registers, dp.ByteOrder), dp);

                default:
                    return registers[0];
            }
        }

        private static double ApplyScale(double raw, ModbusDataPoint dp)
        {
            return raw * dp.Scale + dp.Offset;
        }

        private static ushort ReadUInt16(ushort reg, ModbusByteOrder order)
        {
            switch (order)
            {
                case ModbusByteOrder.BigEndian:
                    return reg;
                case ModbusByteOrder.BigEndianByteSwap:
                    return SwapBytes(reg);
                case ModbusByteOrder.LittleEndian:
                    return SwapBytes(reg);
                case ModbusByteOrder.LittleEndianByteSwap:
                    return reg;
                default:
                    return reg;
            }
        }

        private static uint ReadUInt32(ushort[] registers, int offset, ModbusByteOrder order)
        {
            if (registers.Length < offset + 2)
                throw new InvalidOperationException("32-bit value requires 2 registers.");

            switch (order)
            {
                case ModbusByteOrder.BigEndian:
                    return ((uint)registers[offset] << 16) | registers[offset + 1];

                case ModbusByteOrder.BigEndianByteSwap:
                    return ((uint)SwapBytes(registers[offset]) << 16) | SwapBytes(registers[offset + 1]);

                case ModbusByteOrder.LittleEndian:
                    return ((uint)registers[offset + 1] << 16) | registers[offset];

                case ModbusByteOrder.LittleEndianByteSwap:
                    return ((uint)SwapBytes(registers[offset + 1]) << 16) | SwapBytes(registers[offset]);

                default:
                    return ((uint)registers[offset] << 16) | registers[offset + 1];
            }
        }

        private static double ReadDouble(ushort[] registers, ModbusByteOrder order)
        {
            if (registers.Length < 4)
                throw new InvalidOperationException("Double value requires 4 registers.");

            var high = ReadUInt32(registers, 0, order);
            var low = ReadUInt32(registers, 2, order);
            var bits = ((ulong)high << 32) | low;

            return BitConverter.Int64BitsToDouble(unchecked((long)bits));
        }

        private static ushort SwapBytes(ushort value)
        {
            return (ushort)((value >> 8) | (value << 8));
        }
    }
}
'@

# ---------- 2. IModbusRuntimeManager：增加 Coil 写入方法 ----------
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
        bool TryWriteServerCoil(Guid serviceId, byte unitId, ushort address, bool value);
    }
}
'@

# ---------- 3. ModbusServerEndpoint：增加 TryWriteCoil ----------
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
                Console.WriteLine($"[ModbusServer] write register failed: {ex.Message}");
                return false;
            }
        }

        public bool TryWriteCoil(byte unitId, ushort address, bool value)
        {
            if (!_stores.TryGetValue(unitId, out var store))
                return false;

            try
            {
                store.CoilDiscretes.WritePoints(address, new[] { value });
                return true;
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[ModbusServer] write coil failed: {ex.Message}");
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

# ---------- 4. ModbusRuntimeManager：实现 TryWriteServerCoil ----------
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

        public bool TryWriteServerCoil(Guid serviceId, byte unitId, ushort address, bool value)
        {
            if (!_running.TryGetValue(serviceId, out var endpoint))
                return false;

            if (!(endpoint is ModbusServerEndpoint server))
                return false;

            return server.TryWriteCoil(unitId, address, value);
        }
    }
}
'@

# ---------- 5. ServiceDetail.razor：支持 Bool 写入 + 增删点位自动重启 + 实时刷新 ----------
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
@implements IDisposable

<PageTitle>@(_service?.Name ?? "服务详情")</PageTitle>

<div class="ref-page">
    <div class="ref-toolbar">
        <div class="ref-toolbar-left">
            <h5 class="ref-toolbar-title">
                <span class="ref-title-icon">
                    <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <rect x="3" y="4" width="18" height="16" rx="2"/>
                        <line x1="3" y1="10" x2="21" y2="10"/>
                        <line x1="9" y1="10" x2="9" y2="20"/>
                    </svg>
                </span>
                @(_service?.Name ?? "服务详情")
            </h5>
            @if (_service != null)
            {
                <span class="ref-tag @(_running ? "ref-tag-info" : "ref-tag-default")">
                    @(_running ? "正常" : "已停止")
                </span>
                <span class="ref-tag ref-tag-default">
                    @(string.IsNullOrWhiteSpace(_service.Category) ? "未分类" : _service.Category)
                </span>
            }
        </div>

        <div class="ref-toolbar-right">
            @if (_service != null)
            {
                @if (_running)
                {
                    <button class="ref-btn" @onclick="StopAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                            <circle cx="12" cy="12" r="10"/>
                            <line x1="8" y1="12" x2="16" y2="12"/>
                        </svg>
                        停止服务
                    </button>
                }
                else
                {
                    <button class="ref-btn" @onclick="StartAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                            <polygon points="5 3 19 12 5 21 5 3"/>
                        </svg>
                        启动服务
                    </button>
                }
                <a class="ref-btn" href="@($"/services/edit/{_service.Id}")">
                    <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                        <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                        <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                    </svg>
                    编辑服务
                </a>
            }
            <a class="ref-btn" href="/services">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                    <line x1="19" y1="12" x2="5" y2="12"/>
                    <polyline points="12 19 5 12 12 5"/>
                </svg>
                返回列表
            </a>
        </div>
    </div>

    @if (_service == null)
    {
        <div class="text-muted py-4 text-center">加载中...</div>
    }
    else
    {
        <div class="ref-info-grid">
            <div><span class="label">角色：</span><span class="value">@_service.Role</span></div>
            <div><span class="label">数据分类：</span><span class="value">@(string.IsNullOrWhiteSpace(_service.Category) ? "未分类" : _service.Category)</span></div>
            <div><span class="label">传输方式：</span><span class="value">Modbus @_service.TransportType</span></div>
            <div><span class="label">站号(UnitId)：</span><span class="value">@_service.UnitId</span></div>
            <div><span class="label">端点：</span><span class="value">@FormatEndpoint(_service)</span></div>
        </div>

        <div class="ref-toolbar" style="margin-bottom: 10px;">
            <div class="ref-toolbar-left">
                <h6 class="mb-0 fw-semibold" style="font-size: 14px;">数据点列表</h6>
            </div>
            <div class="ref-toolbar-right">
                <select class="ref-select" @bind="_selectedCategory">
                    <option value="">全部分类</option>
                    @foreach (var cat in _categories)
                    {
                        <option value="@cat">@cat</option>
                    }
                </select>
                <input class="ref-search-input" placeholder="搜索点位名称..." @bind="_keyword" @bind:event="oninput" />
                <button class="ref-btn" @onclick="ApplyFilter">查询</button>
            </div>
        </div>

        <div class="ref-table-wrap">
            <table class="ref-table">
                <thead>
                    <tr>
                        <th style="width: 70px;">序号</th>
                        <th>名称</th>
                        <th>数据分类</th>
                        <th>寄存器类型</th>
                        <th style="width: 90px;">地址</th>
                        <th>数据类型</th>
                        <th style="width: 100px;">当前值</th>
                        <th style="width: 90px;">状态</th>
                        <th style="width: 240px;">操作</th>
                    </tr>
                </thead>
                <tbody>
                    @if (_filteredPoints == null || !_filteredPoints.Any())
                    {
                        <tr>
                            <td colspan="9" class="text-muted" style="padding: 28px;">暂无数据点，请在下方添加</td>
                        </tr>
                    }
                    else
                    {
                        var idx = 0;
                        foreach (var dp in _filteredPoints)
                        {
                            idx++;
                            <tr>
                                <td>@idx</td>
                                <td style="font-weight: 500;">@dp.Name</td>
                                <td>
                                    <span class="ref-tag ref-tag-default">@(string.IsNullOrWhiteSpace(dp.Category) ? "未分类" : dp.Category)</span>
                                </td>
                                <td>@dp.RegisterType</td>
                                <td>@dp.Address</td>
                                <td>@dp.DataType</td>
                                <td style="font-weight: 600; color: #1677ff;">@GetCurrentValue(dp)</td>
                                <td>
                                    @if (_running)
                                    {
                                        <span class="ref-tag ref-tag-info">正常</span>
                                    }
                                    else
                                    {
                                        <span class="ref-tag ref-tag-default">已停止</span>
                                    }
                                </td>
                                <td>
                                    <div class="ref-actions">
                                        @if (CanWrite(dp))
                                        {
                                            <div class="ref-inline-write">
                                                @if (dp.DataType == ModbusDataType.Bool)
                                                {
                                                    <select class="form-select form-select-sm"
                                                            style="width: 76px; height: 28px; padding: 2px 6px; font-size: 12px;"
                                                            value="@GetWriteInput(dp.Id)"
                                                            @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())">
                                                        <option value="0">0 (False)</option>
                                                        <option value="1">1 (True)</option>
                                                    </select>
                                                }
                                                else
                                                {
                                                    <input type="number"
                                                           value="@GetWriteInput(dp.Id)"
                                                           @onchange="e => SetWriteInput(dp.Id, e.Value?.ToString())" />
                                                }
                                                <button class="ref-btn ref-btn-primary"
                                                        style="height: 28px; padding: 0 8px; font-size: 12px;"
                                                        @onclick="() => WriteAsync(dp)">
                                                    <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                                                        <path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/>
                                                        <path d="M18.5 2.5a2.121 2.121 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/>
                                                    </svg>
                                                    写入
                                                </button>
                                            </div>
                                        }
                                        <button class="ref-icon-btn danger" title="删除" @onclick="() => DeleteDataPointAsync(dp)">
                                            <svg width="16" height="16" class="ref-icon-delete" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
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

        <div class="ref-form-panel">
            <div class="ref-form-title">
                <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="#1677ff" stroke-width="2">
                    <line x1="12" y1="5" x2="12" y2="19"/>
                    <line x1="5" y1="12" x2="19" y2="12"/>
                </svg>
                添加数据点
            </div>
            <div class="row g-2 align-items-center">
                <div class="col-md-2">
                    <input class="form-control form-control-sm" placeholder="名称，如 HR-101" @bind="_newDpName" />
                </div>
                <div class="col-md-2">
                    <select class="form-select form-select-sm" @bind="_newDpCategory">
                        @foreach (var cat in _categories)
                        {
                            <option value="@cat">@cat</option>
                        }
                        <option value="__NEW__">+ 新建分类...</option>
                    </select>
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
                    <button class="ref-btn ref-btn-primary w-100" @onclick="AddDataPointAsync">
                        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5">
                            <line x1="12" y1="5" x2="12" y2="19"/>
                            <line x1="5" y1="12" x2="19" y2="12"/>
                        </svg>
                        添加
                    </button>
                </div>
            </div>

            @if (_newDpCategory == "__NEW__")
            {
                <div class="row g-2 mt-2">
                    <div class="col-md-4">
                        <input class="form-control form-control-sm"
                               placeholder="输入新分类名称，例如：上舱"
                               @bind="_customCategory" />
                    </div>
                </div>
            }
        </div>
    }
</div>

@code {
    [Parameter] public Guid Id { get; set; }

    private ModbusService _service;
    private bool _running;

    private List<ModbusDataPoint> _filteredPoints = new();
    private List<string> _categories = new();
    private string _selectedCategory = "";
    private string _keyword = "";

    private string _newDpName;
    private string _newDpCategory = "";
    private string _customCategory;
    private ModbusRegisterType _newDpRegisterType = ModbusRegisterType.HoldingRegister;
    private ushort _newDpAddress;
    private ModbusDataType _newDpDataType = ModbusDataType.UInt16;

    private readonly Dictionary<Guid, string> _writeInputs = new Dictionary<Guid, string>();
    private System.Threading.Timer _timer;

    protected override async Task OnInitializedAsync()
    {
        await ReloadAsync();

        _timer = new System.Threading.Timer(_ => InvokeAsync(() =>
        {
            StateHasChanged();
        }), null, 1000, 1000);
    }

    private async Task ReloadAsync()
    {
        using var db = DbFactory.CreateDbContext();
        _service = await db.ModbusServices
            .Include(s => s.DataPoints)
            .AsSplitQuery()
            .FirstOrDefaultAsync(s => s.Id == Id);

        _running = RuntimeManager.IsRunning(Id);

        var cats = new List<string>();
        if (_service != null)
        {
            if (!string.IsNullOrWhiteSpace(_service.Category) && _service.Category != "未分类")
                cats.Add(_service.Category);

            if (_service.DataPoints != null)
            {
                cats.AddRange(_service.DataPoints.Select(d =>
                    string.IsNullOrWhiteSpace(d.Category) ? "未分类" : d.Category));
            }
        }

        if (!cats.Contains("未分类"))
            cats.Add("未分类");

        _categories = cats.Distinct().OrderBy(x => x == "未分类" ? "ZZZ" : x).ToList();

        if (string.IsNullOrWhiteSpace(_selectedCategory) || !_categories.Contains(_selectedCategory))
            _selectedCategory = "";

        if (string.IsNullOrWhiteSpace(_newDpCategory) || _newDpCategory == "__NEW__")
        {
            if (!string.IsNullOrWhiteSpace(_selectedCategory))
                _newDpCategory = _selectedCategory;
            else
                _newDpCategory = _categories.FirstOrDefault() ?? "未分类";
        }
        else if (!_categories.Contains(_newDpCategory))
        {
            _newDpCategory = _categories.FirstOrDefault() ?? "未分类";
        }

        ApplyFilter();
    }

    private bool CanWrite(ModbusDataPoint dp)
    {
        if (_service == null || _service.Role != ModbusRole.Server || dp.ReadOnly)
            return false;

        if (dp.RegisterType != ModbusRegisterType.HoldingRegister && dp.RegisterType != ModbusRegisterType.Coil)
            return false;

        if (dp.RegisterType == ModbusRegisterType.Coil)
            return dp.DataType == ModbusDataType.Bool;

        return dp.DataType == ModbusDataType.UInt16
            || dp.DataType == ModbusDataType.Int16
            || dp.DataType == ModbusDataType.Bool;
    }

    private void ApplyFilter()
    {
        if (_service?.DataPoints == null)
        {
            _filteredPoints = new List<ModbusDataPoint>();
            return;
        }

        IEnumerable<ModbusDataPoint> q = _service.DataPoints;

        if (!string.IsNullOrWhiteSpace(_selectedCategory))
        {
            q = q.Where(d =>
            {
                var cat = string.IsNullOrWhiteSpace(d.Category) ? "未分类" : d.Category;
                return cat.Equals(_selectedCategory, StringComparison.OrdinalIgnoreCase);
            });
        }

        if (!string.IsNullOrWhiteSpace(_keyword))
        {
            var kw = _keyword.Trim();
            q = q.Where(d =>
                (d.Name?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false) ||
                (d.Category?.Contains(kw, StringComparison.OrdinalIgnoreCase) ?? false));
        }

        _filteredPoints = q.OrderBy(d => d.Address).ToList();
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
        {
            if (v is bool b)
                return b ? "1 (True)" : "0 (False)";
            return v.ToString();
        }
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
        var raw = GetWriteInput(dp.Id);

        if (dp.DataType == ModbusDataType.Bool)
        {
            bool boolVal = raw == "1" || string.Equals(raw, "true", StringComparison.OrdinalIgnoreCase);

            bool ok;
            if (dp.RegisterType == ModbusRegisterType.Coil)
            {
                ok = RuntimeManager.TryWriteServerCoil(Id, _service.UnitId, dp.Address, boolVal);
            }
            else
            {
                ok = RuntimeManager.TryWriteServerHoldingRegister(Id, _service.UnitId, dp.Address, boolVal ? (ushort)1 : (ushort)0);
            }

            if (ok)
                TagStore.Set(dp.Id, boolVal);
            else
                System.Console.WriteLine("[ServiceDetail] Bool 写入失败（服务未运行）");
        }
        else
        {
            if (!ushort.TryParse(raw, out var value))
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

        string category;
        if (_newDpCategory == "__NEW__")
        {
            category = string.IsNullOrWhiteSpace(_customCategory) ? "未分类" : _customCategory.Trim();
        }
        else
        {
            category = string.IsNullOrWhiteSpace(_newDpCategory) ? "未分类" : _newDpCategory.Trim();
        }

        using (var db = DbFactory.CreateDbContext())
        {
            var dp = new ModbusDataPoint
            {
                ServiceId = Id,
                ModbusUnitId = null,
                Name = _newDpName.Trim(),
                Category = category,
                RegisterType = _newDpRegisterType,
                Address = _newDpAddress,
                Length = 1,
                DataType = _newDpDataType,
                Scale = 1,
                Offset = 0
            };

            db.ModbusDataPoints.Add(dp);
            await db.SaveChangesAsync();
        }

        // 如果服务正在运行，重启以重新初始化从站寄存器区
        if (RuntimeManager.IsRunning(Id))
        {
            await RuntimeManager.StopAsync(Id);
            await Task.Delay(200);
            await RuntimeManager.StartAsync(Id);
        }

        _newDpName = null;
        _newDpAddress = 0;
        _customCategory = null;

        await ReloadAsync();
        _newDpCategory = _categories.Contains(category) ? category : (_categories.FirstOrDefault() ?? "未分类");
    }

    private async Task DeleteDataPointAsync(ModbusDataPoint dp)
    {
        using (var db = DbFactory.CreateDbContext())
        {
            var d = await db.ModbusDataPoints.FirstOrDefaultAsync(x => x.Id == dp.Id);
            if (d != null)
            {
                db.ModbusDataPoints.Remove(d);
                await db.SaveChangesAsync();
            }
        }

        if (RuntimeManager.IsRunning(Id))
        {
            await RuntimeManager.StopAsync(Id);
            await Task.Delay(200);
            await RuntimeManager.StartAsync(Id);
        }

        await ReloadAsync();
    }

    public void Dispose()
    {
        _timer?.Dispose();
    }
}
'@

# ---------- 6. 清理缓存并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 7. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "feat(modbus): support bool/coil write and auto-restart server on datapoint changes"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3