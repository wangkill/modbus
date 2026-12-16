# ============================================================
# 阶段 3 一键脚本：多 Master 采集引擎（TCP + RTU）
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

# ---------- 1. IModbusEndpoint 抽象 ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/IModbusEndpoint.cs" @'
using System;
using System.Threading.Tasks;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public interface IModbusEndpoint
    {
        Guid ServiceId { get; }
        Task StopAsync();
    }
}
'@

# ---------- 2. 值转换器 ----------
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

# ---------- 3. Master 采集端点 ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusMasterEndpoint.cs" @'
using System;
using System.Collections.Generic;
using System.IO.Ports;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using NModbus;
using NModbus.Serial;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public class ModbusMasterEndpoint : IModbusEndpoint
    {
        private readonly ModbusService _service;
        private readonly IReadOnlyList<ModbusDataPoint> _dataPoints;
        private readonly ITagValueStore _store;
        private readonly ModbusFactory _factory = new ModbusFactory();

        private IModbusMaster _master;
        private TcpClient _tcpClient;
        private SerialPort _serialPort;
        private CancellationTokenSource _cts;
        private Task _loopTask;

        public ModbusMasterEndpoint(
            ModbusService service,
            IReadOnlyList<ModbusDataPoint> dataPoints,
            ITagValueStore store)
        {
            _service = service;
            _dataPoints = dataPoints;
            _store = store;
        }

        public Guid ServiceId => _service.Id;

        public void Start(CancellationToken ct = default)
        {
            _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            _loopTask = Task.Run(() => PollLoopAsync(_cts.Token));
        }

        private async Task PollLoopAsync(CancellationToken ct)
        {
            var interval = _service.PollingIntervalMs ?? 1000;
            if (interval < 100) interval = 100;

            while (!ct.IsCancellationRequested)
            {
                try
                {
                    EnsureConnected();

                    foreach (var dp in _dataPoints)
                    {
                        if (ct.IsCancellationRequested) break;

                        try
                        {
                            ReadPoint(dp);
                        }
                        catch (Exception ex)
                        {
                            Console.WriteLine($"[ModbusMaster] Read '{dp.Name}' failed: {ex.Message}");
                            DisposeConnection();
                            break;
                        }
                    }
                }
                catch (Exception ex)
                {
                    Console.WriteLine($"[ModbusMaster] '{_service.Name}' connection failed: {ex.Message}");
                    DisposeConnection();
                }

                try
                {
                    await Task.Delay(interval, ct);
                }
                catch (OperationCanceledException)
                {
                    break;
                }
            }
        }

        private void EnsureConnected()
        {
            if (_master != null) return;

            DisposeConnection();

            switch (_service.TransportType)
            {
                case ModbusTransportType.Tcp:
                    ConnectTcp();
                    break;

                case ModbusTransportType.Rtu:
                    ConnectRtu();
                    break;

                default:
                    throw new NotSupportedException(
                        $"Master transport '{_service.TransportType}' is not supported in phase 3. Use Tcp or Rtu.");
            }
        }

        private void ConnectTcp()
        {
            var host = string.IsNullOrWhiteSpace(_service.Host) ? "127.0.0.1" : _service.Host;
            var port = _service.Port ?? 502;
            var client = new TcpClient();

            try
            {
                var connectTask = client.ConnectAsync(host, port);

                if (!connectTask.Wait(5000))
                    throw new TimeoutException($"Connect to {host}:{port} timed out.");

                client.ReceiveTimeout = _service.ReadTimeoutMs ?? 1000;
                client.SendTimeout = _service.ReadTimeoutMs ?? 1000;

                _master = _factory.CreateMaster(client);
                _tcpClient = client;

                Console.WriteLine($"[ModbusMaster] '{_service.Name}' connected to {host}:{port}");
            }
            catch
            {
                client.Dispose();
                throw;
            }
        }

        private void ConnectRtu()
        {
            if (string.IsNullOrWhiteSpace(_service.SerialPortName))
                throw new InvalidOperationException("SerialPortName is required for RTU.");

            var port = new SerialPort(
                _service.SerialPortName,
                _service.BaudRate ?? 9600,
                ToParity(_service.Parity),
                _service.DataBits ?? 8,
                ToStopBits(_service.StopBits));

            port.ReadTimeout = _service.ReadTimeoutMs ?? 1000;
            port.WriteTimeout = _service.ReadTimeoutMs ?? 1000;

            try
            {
                port.Open();
                var adapter = new SerialPortAdapter(port);
                _master = _factory.CreateRtuMaster(adapter);
                _serialPort = port;

                Console.WriteLine($"[ModbusMaster] '{_service.Name}' opened {_service.SerialPortName}");
            }
            catch
            {
                port.Dispose();
                throw;
            }
        }

        private void ReadPoint(ModbusDataPoint dp)
        {
            var unitId = _service.UnitId;

            switch (dp.RegisterType)
            {
                case ModbusRegisterType.Coil:
                {
                    var values = _master.ReadCoils(unitId, dp.Address, 1);
                    if (values.Length > 0)
                        _store.Set(dp.Id, values[0]);
                    break;
                }

                case ModbusRegisterType.DiscreteInput:
                {
                    var values = _master.ReadInputs(unitId, dp.Address, 1);
                    if (values.Length > 0)
                        _store.Set(dp.Id, values[0]);
                    break;
                }

                case ModbusRegisterType.HoldingRegister:
                {
                    var count = GetRegisterCount(dp.DataType);
                    var registers = _master.ReadHoldingRegisters(unitId, dp.Address, count);
                    _store.Set(dp.Id, ModbusValueConverter.Convert(registers, dp));
                    break;
                }

                case ModbusRegisterType.InputRegister:
                {
                    var count = GetRegisterCount(dp.DataType);
                    var registers = _master.ReadInputRegisters(unitId, dp.Address, count);
                    _store.Set(dp.Id, ModbusValueConverter.Convert(registers, dp));
                    break;
                }
            }
        }

        private static ushort GetRegisterCount(ModbusDataType dataType)
        {
            switch (dataType)
            {
                case ModbusDataType.UInt16:
                case ModbusDataType.Int16:
                case ModbusDataType.Bool:
                    return 1;

                case ModbusDataType.UInt32:
                case ModbusDataType.Int32:
                case ModbusDataType.Float:
                    return 2;

                case ModbusDataType.Double:
                    return 4;

                default:
                    return 1;
            }
        }

        private static Parity ToParity(SerialParity? parity)
        {
            switch (parity)
            {
                case SerialParity.Odd:
                    return Parity.Odd;
                case SerialParity.Even:
                    return Parity.Even;
                default:
                    return Parity.None;
            }
        }

        private static StopBits ToStopBits(SerialStopBits? stopBits)
        {
            return stopBits == SerialStopBits.Two ? StopBits.Two : StopBits.One;
        }

        public async Task StopAsync()
        {
            try { _cts?.Cancel(); } catch { }

            if (_loopTask != null)
                await Task.WhenAny(_loopTask, Task.Delay(2000));

            DisposeConnection();
            try { _cts?.Dispose(); } catch { }
        }

        private void DisposeConnection()
        {
            try { _master?.Dispose(); } catch { }
            _master = null;

            try { _tcpClient?.Dispose(); } catch { }
            _tcpClient = null;

            try { _serialPort?.Dispose(); } catch { }
            _serialPort = null;
        }
    }
}
'@

# ---------- 4. 重写 Server 端点：实现 IModbusEndpoint ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusServerEndpoint.cs" @'
using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using System.Threading.Tasks;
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
        private TcpListener _listener;
        private IModbusSlaveNetwork _network;
        private CancellationTokenSource _cts;
        private Task _listenTask;

        public ModbusServerEndpoint(ModbusService service, IReadOnlyList<ModbusUnit> units)
        {
            _service = service;
            _units = units;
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

            foreach (var unit in _units)
            {
                var store = new DefaultSlaveDataStore();
                InitializeDataStore(store, unit.DataPoints);
                var slave = factory.CreateSlave(unit.UnitId, store);
                _network.AddSlave(slave);
            }

            _cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            _listenTask = _network.ListenAsync(_cts.Token);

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

        public async Task StopAsync()
        {
            try { _cts?.Cancel(); } catch { }

            try
            {
                if (_listenTask != null)
                    await Task.WhenAny(_listenTask, Task.Delay(2000));
            }
            catch { }

            try { _listener?.Stop(); } catch { }
            try { _cts?.Dispose(); } catch { }
        }
    }
}
'@

# ---------- 5. 重写运行时管理器：统一 Server + Master ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusRuntimeManager.cs" @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using ModbusPlatform.Infrastructure.Persistence;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public class ModbusRuntimeManager : IModbusRuntimeManager
    {
        private readonly IServiceScopeFactory _scopeFactory;
        private readonly ITagValueStore _tagValueStore;

        private readonly ConcurrentDictionary<Guid, IModbusEndpoint> _running =
            new ConcurrentDictionary<Guid, IModbusEndpoint>();

        private readonly SemaphoreSlim _lock = new SemaphoreSlim(1, 1);

        public ModbusRuntimeManager(IServiceScopeFactory scopeFactory, ITagValueStore tagValueStore)
        {
            _scopeFactory = scopeFactory;
            _tagValueStore = tagValueStore;
        }

        public async Task StartAsync(Guid serviceId, CancellationToken ct = default)
        {
            await _lock.WaitAsync(ct);
            try
            {
                if (_running.ContainsKey(serviceId)) return;

                using var scope = _scopeFactory.CreateScope();
                var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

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

# ---------- 6. 重写 Startup：种子数据 + 自动启动全部服务 ----------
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
            services.AddDbContext<AppDbContext>(options =>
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

            using (var scope = app.ApplicationServices.CreateScope())
            {
                var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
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
                using var scope = sp.CreateScope();
                var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
                var mgr = sp.GetRequiredService<IModbusRuntimeManager>();

                var services = db.ModbusServices
                    .Where(s => s.Enabled)
                    .ToList();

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

# ---------- 7. 构建校验 ----------
Write-Host ">>> 构建阶段 3..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 8. 提交并推送 ----------
Write-Host ">>> 提交并推送阶段 3..." -ForegroundColor Cyan
git add .
git commit -m "feat(modbus): add multi-master TCP/RTU polling engine and unified runtime manager"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 阶段 3 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 5