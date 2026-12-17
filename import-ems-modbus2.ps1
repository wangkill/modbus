# ============================================================
# 完整导入 MODBUS数据.xlsx -> EMS-Server-TCP（5021）
# 修复：UnitName 命名冲突、Bool 位打包、完整 Razor 页面、EF 迁移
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

# ---------- 1. Domain 实体 ----------
Write-File "ModbusPlatform.Domain/Entities/ModbusDataPoint.cs" @'
using System;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusDataPoint
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public Guid ServiceId { get; set; }
        public Guid? ModbusUnitId { get; set; }

        public string Name { get; set; }
        public string Category { get; set; } = "默认分类";
        public string Description { get; set; }

        /// <summary>工程量单位（如 V、A、kW、℃）</summary>
        public string UnitName { get; set; }

        /// <summary>备注说明</summary>
        public string Remark { get; set; }

        /// <summary>BOOL 类型在 16 位寄存器中的位偏移（0-15）</summary>
        public int BitOffset { get; set; } = 0;

        public ModbusRegisterType RegisterType { get; set; }
        public ushort Address { get; set; }
        public ushort Length { get; set; } = 1;
        public ModbusDataType DataType { get; set; } = ModbusDataType.UInt16;
        public ModbusByteOrder ByteOrder { get; set; } = ModbusByteOrder.BigEndian;

        public double Scale { get; set; } = 1.0;
        public double Offset { get; set; } = 0.0;
        public bool ReadOnly { get; set; } = false;

        public ModbusService Service { get; set; }
        public ModbusUnit Unit { get; set; }
    }
}
'@

# ---------- 2. AppDbContext ----------
Write-File "ModbusPlatform.Infrastructure/Persistence/AppDbContext.cs" @'
using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Domain.Entities;

namespace ModbusPlatform.Infrastructure.Persistence
{
    public class AppDbContext : DbContext
    {
        public AppDbContext(DbContextOptions<AppDbContext> options) : base(options) { }

        public DbSet<ModbusService> ModbusServices { get; set; }
        public DbSet<ModbusUnit> ModbusUnits { get; set; }
        public DbSet<ModbusDataPoint> ModbusDataPoints { get; set; }

        public DbSet<AppUser> AppUsers { get; set; }
        public DbSet<AppRole> AppRoles { get; set; }
        public DbSet<AppMenu> AppMenus { get; set; }
        public DbSet<UserRole> UserRoles { get; set; }
        public DbSet<RoleMenu> RoleMenus { get; set; }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            base.OnModelCreating(modelBuilder);

            modelBuilder.Entity<ModbusService>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(200);
                e.Property(x => x.Category).HasMaxLength(100);
                e.Property(x => x.Description).HasMaxLength(1000);
                e.Property(x => x.Host).HasMaxLength(200);
                e.Property(x => x.SerialPortName).HasMaxLength(50);
                e.HasIndex(x => x.Name);
            });

            modelBuilder.Entity<ModbusUnit>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Description).HasMaxLength(500);
                e.HasOne(x => x.Service)
                    .WithMany(s => s.Units)
                    .HasForeignKey(x => x.ServiceId)
                    .OnDelete(DeleteBehavior.Cascade);
                e.HasIndex(x => new { x.ServiceId, x.UnitId }).IsUnique();
            });

            modelBuilder.Entity<ModbusDataPoint>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(200);
                e.Property(x => x.Category).HasMaxLength(100);
                e.Property(x => x.Description).HasMaxLength(1000);
                e.Property(x => x.UnitName).HasMaxLength(50);
                e.Property(x => x.Remark).HasMaxLength(500);
                e.HasOne(x => x.Service)
                    .WithMany(s => s.DataPoints)
                    .HasForeignKey(x => x.ServiceId)
                    .OnDelete(DeleteBehavior.Cascade);
                e.HasOne(x => x.Unit)
                    .WithMany(u => u.DataPoints)
                    .HasForeignKey(x => x.ModbusUnitId)
                    .OnDelete(DeleteBehavior.Cascade);
                e.HasIndex(x => new { x.ServiceId, x.Name });
            });

            modelBuilder.Entity<AppUser>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.UserName).IsRequired().HasMaxLength(100);
                e.HasIndex(x => x.UserName).IsUnique();
                e.Property(x => x.DisplayName).HasMaxLength(200);
                e.Property(x => x.PasswordHash).IsRequired();
            });

            modelBuilder.Entity<AppRole>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(100);
                e.HasIndex(x => x.Name).IsUnique();
            });

            modelBuilder.Entity<AppMenu>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(100);
                e.Property(x => x.Icon).HasMaxLength(100);
                e.Property(x => x.Path).HasMaxLength(200);
                e.HasOne(x => x.Parent)
                    .WithMany(x => x.Children)
                    .HasForeignKey(x => x.ParentId)
                    .OnDelete(DeleteBehavior.Restrict);
            });

            modelBuilder.Entity<UserRole>(e =>
            {
                e.HasKey(x => new { x.UserId, x.RoleId });
                e.HasOne(x => x.User).WithMany(x => x.UserRoles).HasForeignKey(x => x.UserId);
                e.HasOne(x => x.Role).WithMany(x => x.UserRoles).HasForeignKey(x => x.RoleId);
            });

            modelBuilder.Entity<RoleMenu>(e =>
            {
                e.HasKey(x => new { x.RoleId, x.MenuId });
                e.HasOne(x => x.Role).WithMany(x => x.RoleMenus).HasForeignKey(x => x.RoleId);
                e.HasOne(x => x.Menu).WithMany(x => x.RoleMenus).HasForeignKey(x => x.MenuId);
            });
        }
    }
}
'@

# ---------- 3. ModbusValueConverter ----------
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
                    return GetBit(registers[0], dp.BitOffset);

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

        private static bool GetBit(ushort reg, int bitOffset)
        {
            if (bitOffset < 0 || bitOffset > 15) bitOffset = 0;
            return ((reg >> bitOffset) & 1) == 1;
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

# ---------- 4. 接口 IModbusRuntimeManager ----------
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
        bool TryWriteServerHoldingBit(Guid serviceId, byte unitId, ushort address, int bitOffset, bool value);
        bool TryWriteServerCoil(Guid serviceId, byte unitId, ushort address, bool value);
    }
}
'@

# ---------- 5. ModbusServerEndpoint ----------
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

            System.Console.WriteLine($"[ModbusServer] Started '{_service.Name}' on {ip}:{port}, unitIds=[{string.Join(",", _units.Select(u => u.UnitId))}]");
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
                    System.Console.WriteLine($"[ModbusServer] init point '{dp.Name}' failed: {ex.Message}");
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
                    System.Console.WriteLine($"[ModbusServer] sync loop error: {ex.Message}");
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
                        return coils != null && coils.Length > 0 ? (object)coils[0] : null;
                    }
                    case ModbusRegisterType.DiscreteInput:
                    {
                        var inputs = store.CoilInputs.ReadPoints(dp.Address, len);
                        return inputs != null && inputs.Length > 0 ? (object)inputs[0] : null;
                    }
                }
            }
            catch (Exception ex)
            {
                System.Console.WriteLine($"[ModbusServer] read point '{dp.Name}' failed: {ex.Message}");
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
                System.Console.WriteLine($"[ModbusServer] write register failed: {ex.Message}");
                return false;
            }
        }

        public bool TryWriteHoldingBit(byte unitId, ushort address, int bitOffset, bool value)
        {
            if (!_stores.TryGetValue(unitId, out var store))
                return false;

            if (bitOffset < 0 || bitOffset > 15)
                bitOffset = 0;

            try
            {
                var regs = store.HoldingRegisters.ReadPoints(address, 1);
                ushort current = regs != null && regs.Length > 0 ? regs[0] : (ushort)0;

                if (value)
                    current |= (ushort)(1 << bitOffset);
                else
                    current &= (ushort)~(1 << bitOffset);

                store.HoldingRegisters.WritePoints(address, new[] { current });
                return true;
            }
            catch (Exception ex)
            {
                System.Console.WriteLine($"[ModbusServer] write holding bit failed: {ex.Message}");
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
                System.Console.WriteLine($"[ModbusServer] write coil failed: {ex.Message}");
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

# ---------- 6. ModbusRuntimeManager ----------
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
                    System.Console.WriteLine($"[ModbusRuntime] Stopped service {serviceId}");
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

        public bool TryWriteServerHoldingBit(Guid serviceId, byte unitId, ushort address, int bitOffset, bool value)
        {
            if (!_running.TryGetValue(serviceId, out var endpoint))
                return false;

            if (!(endpoint is ModbusServerEndpoint server))
                return false;

            return server.TryWriteHoldingBit(unitId, address, bitOffset, value);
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

# ---------- 7. EmsModbusSeeder ----------
Write-File "ModbusPlatform.Infrastructure/Persistence/EmsModbusSeeder.cs" @'
using System;
using System.Collections.Generic;
using System.Linq;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Persistence
{
    public static class EmsModbusSeeder
    {
        public static void Seed(AppDbContext db)
        {
            const string serviceName = "EMS-Server-TCP";
            if (db.ModbusServices.Any(s => s.Name == serviceName))
                return;

            var service = new ModbusService
            {
                Name = serviceName,
                Category = "储能EMS",
                Description = "根据 MODBUS数据.xlsx 导入的 EMS Modbus TCP 服务（40001 对应协议地址 0）",
                Role = ModbusRole.Server,
                TransportType = ModbusTransportType.Tcp,
                Host = "127.0.0.1",
                Port = 5021,
                UnitId = 1,
                Enabled = true
            };

            var points = BuildAllDataPoints();
            foreach (var dp in points)
            {
                dp.Service = service;
                service.DataPoints.Add(dp);
            }

            db.ModbusServices.Add(service);
            db.SaveChanges();

            System.Console.WriteLine($"[EmsModbusSeeder] 已创建 {serviceName}，共导入 {points.Count} 个数据点");
        }

        private static List<ModbusDataPoint> BuildAllDataPoints()
        {
            var list = new List<ModbusDataPoint>();

            int Addr(int ams) => ams - 40001;

            void AddNumber(string category, string name, ModbusDataType dataType, string unit, double scale, int ams, string remark = null)
            {
                list.Add(new ModbusDataPoint
                {
                    Name = name,
                    Category = category,
                    UnitName = unit,
                    Scale = scale,
                    Offset = 0,
                    RegisterType = ModbusRegisterType.HoldingRegister,
                    Address = (ushort)Addr(ams),
                    Length = 1,
                    DataType = dataType,
                    ByteOrder = ModbusByteOrder.BigEndian,
                    Remark = remark,
                    Description = remark
                });
            }

            void AddBoolPack(string category, int ams, params string[] names)
            {
                var baseAddr = Addr(ams);
                for (int i = 0; i < names.Length; i++)
                {
                    list.Add(new ModbusDataPoint
                    {
                        Name = names[i],
                        Category = category,
                        RegisterType = ModbusRegisterType.HoldingRegister,
                        Address = (ushort)baseAddr,
                        Length = 1,
                        BitOffset = i,
                        DataType = ModbusDataType.Bool,
                        Scale = 1,
                        Offset = 0
                    });
                }
            }

            // 心跳
            AddNumber("心跳", "心跳（左舷）", ModbusDataType.UInt16, "", 1, 40001, "0~65535自增");
            AddNumber("心跳", "心跳（右舷）", ModbusDataType.UInt16, "", 1, 40002, "0~65535自增");
            AddNumber("心跳", "心跳（云览）", ModbusDataType.UInt16, "", 1, 40003, "0~65535自增");

            // 1# / 2# 系统
            void AddPowerChannel(string prefix, int baseAms, bool isSecond)
            {
                AddBoolPack($"{prefix}直流母排", baseAms,
                    $"{prefix}直流母排电压高报警",
                    $"{prefix}直流母排电压低报警",
                    $"{prefix}直流母排绝缘低报警",
                    $"{prefix}直流母排预充失败报警",
                    $"{prefix}配电板综合故障",
                    $"{prefix}电池进线断路器状态",
                    $"{prefix}电池进线熔断器动作",
                    $"{prefix}箱式电源柜本地/远程",
                    $"{prefix}电池进线断路器急停",
                    $"{prefix}EMS AC220V电源丢失报警",
                    $"{prefix}EMS DC24V电源丢失报警",
                    $"{prefix}EMS 冗余电源模块报警",
                    $"{prefix}能量管理系统故障"
                );

                var dType = isSecond ? ModbusDataType.UInt16 : ModbusDataType.Int16;
                AddNumber($"{prefix}直流母排", $"{prefix}直流母排电压", dType, "V", 0.1, baseAms + 1);
                AddNumber($"{prefix}直流母排", $"{prefix}直流母排功率", dType, "kW", 0.1, baseAms + 2);

                int invBase = isSecond ? 40033 : 40010;
                AddBoolPack($"{prefix}日用逆变器", invBase,
                    $"{prefix}日用逆变器运行",
                    $"{prefix}日用逆变器急停",
                    $"{prefix}日用逆变器警告",
                    $"{prefix}日用逆变器故障",
                    $"{prefix}日用逆变器快熔故障",
                    $"{prefix}日用逆变器直流侧电压低报警",
                    $"{prefix}日用逆变器过载报警",
                    $"{prefix}日用逆变器通讯故障报警",
                    $"{prefix}日用逆变器电抗器温度高预警",
                    $"{prefix}日用逆变器冷却风机故障",
                    $"{prefix}日用逆变器隔离变压器原边断路器合/分闸状态",
                    $"{prefix}日用逆变器隔离变压器副边断路器合/分闸状态",
                    $"{prefix}日用逆变器启动失败报警",
                    $"{prefix}日用逆变器预充失败报警",
                    $"{prefix}日用逆变器放电指示",
                    $"{prefix}日用逆变器充电指示"
                );
                AddBoolPack($"{prefix}日用逆变器", invBase + 1,
                    $"{prefix}日用逆变器功率器件温度高预警",
                    $"{prefix}日用逆变器预充磁故障",
                    $"{prefix}日用逆变器功率器件温度高报警",
                    $"{prefix}日用逆变器功率器件温度高故障"
                );

                AddNumber($"{prefix}日用逆变器", $"{prefix}日用逆变器输入直流电压", ModbusDataType.UInt16, "V", 0.1, invBase + 2);
                AddNumber($"{prefix}日用逆变器", $"{prefix}日用逆变器输出交流电压", ModbusDataType.UInt16, "V", 0.1, invBase + 3);
                AddNumber($"{prefix}日用逆变器", $"{prefix}日用逆变器输出交流电流", ModbusDataType.UInt16, "A", 0.1, invBase + 4);
                AddNumber($"{prefix}日用逆变器", $"{prefix}日用逆变器输出频率", ModbusDataType.UInt16, "Hz", 0.01, invBase + 5);
                AddNumber($"{prefix}日用逆变器", $"{prefix}日用逆变器功率器件温度", ModbusDataType.UInt16, "℃", 1, invBase + 6);
                AddNumber($"{prefix}日用逆变器",
                    isSecond ? $"{prefix}日用逆变器功率" : $"{prefix}日用逆变器输出功率",
                    ModbusDataType.UInt16, "kW", 0.1, invBase + 7);

                int propBase = isSecond ? 40041 : 40020;
                AddBoolPack($"{prefix}推进系统", propBase,
                    $"{prefix}推进系统报警",
                    $"{prefix}推进变频器通讯故障",
                    $"{prefix}推进变频器故障",
                    $"{prefix}推进急停",
                    $"{prefix}推进熔断器故障",
                    $"{prefix}推进主断路器异常脱扣",
                    $"{prefix}推进母排欠压",
                    $"{prefix}推进电机DE温度过高故障",
                    $"{prefix}推进电机NDE温度过高故障",
                    $"{prefix}推进电机U相绕组温度过高故障",
                    $"{prefix}推进电机V相绕组温度过高故障",
                    $"{prefix}推进电机W相绕组温度过高故障",
                    $"{prefix}推进电机推力轴承温度过高故障",
                    $"{prefix}推进变频器模块温度过高故障",
                    $"{prefix}推进电机过流故障（超150%）",
                    $"{prefix}推进电机超速故障"
                );
                AddBoolPack($"{prefix}推进系统", propBase + 1,
                    $"{prefix}推进一级功率限制",
                    $"{prefix}推进二级功率限制",
                    $"{prefix}推进降速越控报警",
                    $"{prefix}推进停机越控报警"
                );

                AddNumber($"{prefix}推进系统", $"{prefix}推进电机U相绕组温度", ModbusDataType.UInt16, "℃", 1, propBase + 2);
                AddNumber($"{prefix}推进系统", $"{prefix}推进电机V相绕组温度", ModbusDataType.UInt16, "℃", 1, propBase + 3);
                AddNumber($"{prefix}推进系统", $"{prefix}推进电机W相绕组温度", ModbusDataType.UInt16, "℃", 1, propBase + 4);
                AddNumber($"{prefix}推进系统", $"{prefix}推进电机驱动端轴承温度", ModbusDataType.UInt16, "℃", 1, propBase + 5);
                AddNumber($"{prefix}推进系统", $"{prefix}推进电机非驱动端轴承温度", ModbusDataType.UInt16, "℃", 1, propBase + 6);
                AddNumber($"{prefix}推进系统", $"{prefix}推进电机机械功率", ModbusDataType.UInt16, "kW", 0.1, propBase + 7);
                AddNumber($"{prefix}推进系统", $"{prefix}推进电机转速", ModbusDataType.UInt16, "RPM", 1, propBase + 8);
            }

            AddPowerChannel("1#", 40004, false);
            AddPowerChannel("2#", 40030, true);

            // 直流配电板水冷柜
            AddBoolPack("直流配电板水冷柜", 40050,
                "直流母联隔离开关闭合状态",
                "水冷装置综合故障",
                "水冷装置冷却介质泄露",
                "水冷装置供液流量低",
                "水冷装置供液温度高",
                "水冷装置回液压力低",
                "水冷装置主泵电机故障",
                "水冷装置备泵电机故障",
                "水冷装置泵主电源故障",
                "水冷装置泵备用电源故障",
                "1#冷却水总用泵故障",
                "1#冷却水总用泵运行反馈",
                "1#冷却水总用泵过载反馈",
                "2#冷却水总用泵故障",
                "2#冷却水总用泵运行反馈",
                "2#冷却水总用泵过载反馈"
            );

            // 电池报警 4 组
            void AddBatteryAlarmGroup(int groupNo, int baseAms)
            {
                var cat = $"电池报警-{groupNo}组";
                AddBoolPack(cat, baseAms,
                    "极限过压报警", "电芯过放故障", "极限过温报警", "极限过流故障",
                    "急停回路报警", "热失控故障", "可燃气体高报", "可燃气体低报",
                    "二级火灾报警", "极限欠压故障", "电池系统自保护故障"
                );
                AddBoolPack(cat, baseAms + 1,
                    "电芯过压报警", "电芯过压预故障", "单体过压故障", "电芯欠压故障",
                    "电芯电压采样故障", "高压过压报警", "高压过压预故障", "高压过压故障",
                    "高压欠压故障", "电芯高温预故障", "电芯高温故障", "电池舱环境高温",
                    "环境低温故障", "温度检测故障", "放电过流故障", "SBMS充电电流超限故障"
                );
                AddBoolPack(cat, baseAms + 2,
                    "脉冲回冲电流超限", "供电电压异常", "绝缘过低预故障", "绝缘过低预故障",
                    "高压状态绝缘过低报警", "高压状态绝缘过低故障", "控制器与BMS通讯故障",
                    "支路内部通讯故障", "BMS内部通讯故障", "支路高压断路", "高压互锁",
                    "主正接触器无法断开", "主负接触器无法断开", "断路器异常合闸",
                    "编码异常", "高压插座过温故障"
                );
                AddBoolPack(cat, baseAms + 3,
                    "电池舱环境高温故障", "MBMS充电电流超限", "BMS故障", "MBMS放电电流超限",
                    "插座1过温故障", "插座2过温故障", "插座3过温故障", "插座4过温故障",
                    "主路熔断器断开", "消防喷洒", "一级火警信号"
                );
                AddBoolPack(cat, baseAms + 4,
                    "电芯欠压预故障", "高压欠压预故障", "电芯高温报警", "电池舱环境高温预故障",
                    "SBMS放电过流预故障", "SBMS放电过流预故障", "SOC差异大预故障", "SOC差异大故障",
                    "SOC低预故障", "SOC低故障", "绝缘低预故障", "充电插座1过温报警",
                    "充电插座2过温报警", "充电插座3过温报警", "充电插座4过温报警"
                );
                AddBoolPack(cat, baseAms + 5,
                    "电芯过压报警", "电芯过压预故障", "电芯过压故障", "电芯欠压报警",
                    "电芯欠压预故障", "电芯欠压故障", "电芯极限欠压故障", "高压过压报警",
                    "高压过压预故障", "高压过压故障", "高压欠压报警", "高压欠压预故障",
                    "高压欠压故障", "电池舱环境温度高报警", "环境温度过低报警", "电芯低温报警"
                );
                AddBoolPack(cat, baseAms + 6,
                    "电芯温差大", "SBMS放电过流报警", "SBMS充电流超限报警", "SBMS回充电流超限预故障",
                    "电芯一致性差报警", "SOC差异大报警", "电池SOC低报警", "电池SOC低预故障",
                    "电池SOC低故障", "电池系统绝缘低报警", "高压状态绝缘过低报警",
                    "主正接触器无法闭合", "主负接触器无法闭合", "支路间存在压差报警",
                    "支路间存在压差故障", "上高压失败"
                );
                AddBoolPack(cat, baseAms + 7,
                    "环境温度采样故障", "BMSDC24V供电电源故障", "BMSAC220V供电电源故障", "充电插座NTC故障",
                    "DCDC过压故障", "DCDC欠压故障", "DCDC过流保护", "DCDC过温保护",
                    "DCDC短路故障", "DCDC通讯故障", "UPS市电异常", "UPS电池电压低",
                    "UPS故障", "UPSEEPROM故障", "UPS过载", "UPS通信故障"
                );
                AddBoolPack(cat, baseAms + 8,
                    "出水温度过低", "水泵过载故障", "风机过载保护", "压缩机故障",
                    "压缩低压低", "压缩高压高", "电加热保护", "低液位保护",
                    "过滤器压差保护", "进水压力低", "出水温度高", "进水压力高",
                    "出水压力高", "出水压力过低", "进水温度过高", "进水温度过低"
                );
                AddBoolPack(cat, baseAms + 9,
                    "液冷通信故障", "感烟报警", "感温报警", "消防手报",
                    "电池仓门开", "综合故障", "药剂瓶电磁阀开", "A瓶组故障",
                    "A瓶就地开启", "B瓶就地开启", "A瓶组启动瓶启动电磁阀开", "A瓶组药剂瓶电磁阀开",
                    "B瓶组启动瓶启动电磁阀开", "B瓶组药剂瓶电磁阀开", "消防通信故障"
                );
                AddBoolPack(cat, baseAms + 10,
                    "通风系统故障", "通风系统急停", "逆变器故障", "除湿机1故障",
                    "除湿机2故障", "开关电源1故障", "开关电源2故障", "电气舱浸水",
                    "排气系统故障", "消防舱门开", "急停本地断线", "遥控急停断线",
                    "水冷单元急停断线", "照明系统急停断线", "水冷单元急停", "照明系统急停"
                );
                AddBoolPack(cat, baseAms + 11,
                    "DCDC熔断器故障", "交换机故障", "消防系统启动管路故障", "上舱1#浸水",
                    "上舱2#浸水", "上舱1#浸水", "下舱2#浸水", "EMS通讯故障"
                );
            }

            for (int g = 0; g < 4; g++)
                AddBatteryAlarmGroup(g + 1, 40060 + g * 20);

            // 电池数据 4 组
            void AddBatteryDataGroup(int groupNo, int baseAms)
            {
                var cat = $"电池数据-{groupNo}组";
                AddNumber(cat, "系统SOC", ModbusDataType.UInt16, "%", 0.1, baseAms);
                AddNumber(cat, "系统SOH", ModbusDataType.UInt16, "%", 0.1, baseAms + 1);
                AddNumber(cat, "箱式电源状态", ModbusDataType.UInt16, "", 1, baseAms + 2, "0:待机，2:放电，1:充电");
                AddNumber(cat, "系统电流", ModbusDataType.Int16, "A", 0.1, baseAms + 3, "正为放电,负为充电");
                AddNumber(cat, "系统电压", ModbusDataType.Int16, "V", 0.1, baseAms + 4);
                AddNumber(cat, "系统功率", ModbusDataType.Int16, "kW", 0.1, baseAms + 5, "电压*电流,正为放电,负为充电,kw");
                AddNumber(cat, "系统绝缘电阻", ModbusDataType.UInt16, "kΩ", 1, baseAms + 6);
                AddNumber(cat, "系统最高单体电压", ModbusDataType.UInt16, "V", 0.001, baseAms + 7);
                AddNumber(cat, "系统最高单体电压簇号", ModbusDataType.UInt16, "", 1, baseAms + 8);
                AddNumber(cat, "系统最高单体电压电芯号", ModbusDataType.UInt16, "", 1, baseAms + 9);
                AddNumber(cat, "系统最低单体电压", ModbusDataType.UInt16, "V", 0.001, baseAms + 10);
                AddNumber(cat, "系统最低单体电压簇号", ModbusDataType.UInt16, "", 1, baseAms + 11);
                AddNumber(cat, "系统最低单体电压电芯号", ModbusDataType.UInt16, "", 1, baseAms + 12);
                AddNumber(cat, "系统最高单体温度", ModbusDataType.Int16, "℃", 0.1, baseAms + 13);
                AddNumber(cat, "系统最高单体温度簇号", ModbusDataType.UInt16, "", 1, baseAms + 14);
                AddNumber(cat, "系统最高单体温度电芯号", ModbusDataType.UInt16, "", 1, baseAms + 15);
                AddNumber(cat, "系统最低单体温度", ModbusDataType.Int16, "℃", 0.1, baseAms + 16);
                AddNumber(cat, "系统最低单体温度簇号", ModbusDataType.UInt16, "", 1, baseAms + 17);
                AddNumber(cat, "系统最低单体温度电芯号", ModbusDataType.UInt16, "", 1, baseAms + 18);
            }

            for (int g = 0; g < 4; g++)
                AddBatteryDataGroup(g + 1, 40140 + g * 20);

            return list;
        }
    }
}
'@

# ---------- 8. DbInitializer ----------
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
'@

# ---------- 9. ServiceDetail.razor（完整重写） ----------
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
                <h6 class="mb-0 fw-semibold" style="font-size: 14px;">数据点列表（共 @(_service.DataPoints?.Count ?? 0) 个）</h6>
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
                        <th style="width: 60px;">序号</th>
                        <th>名称</th>
                        <th>数据分类</th>
                        <th>寄存器类型</th>
                        <th style="width: 80px;">地址</th>
                        <th style="width: 85px;">单位/位</th>
                        <th>数据类型</th>
                        <th style="width: 90px;">当前值</th>
                        <th style="width: 85px;">状态</th>
                        <th style="width: 230px;">操作</th>
                    </tr>
                </thead>
                <tbody>
                    @if (_filteredPoints == null || !_filteredPoints.Any())
                    {
                        <tr>
                            <td colspan="10" class="text-muted" style="padding: 28px;">暂无数据点，请在下方添加</td>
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
                                <td>
                                    @if (!string.IsNullOrWhiteSpace(dp.UnitName))
                                    {
                                        <span>@dp.UnitName</span>
                                    }
                                    else if (dp.DataType == ModbusDataType.Bool)
                                    {
                                        <span class="text-muted">位@(dp.BitOffset)</span>
                                    }
                                    else
                                    {
                                        <span class="text-muted">-</span>
                                    }
                                </td>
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
                                                        <option value="0">0</option>
                                                        <option value="1">1</option>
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

        _filteredPoints = q.OrderBy(d => d.Address).ThenBy(d => d.BitOffset).ToList();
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
                return b ? "1" : "0";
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
                ok = RuntimeManager.TryWriteServerCoil(Id, _service.UnitId, dp.Address, boolVal);
            else
                ok = RuntimeManager.TryWriteServerHoldingBit(Id, _service.UnitId, dp.Address, dp.BitOffset, boolVal);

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
            category = string.IsNullOrWhiteSpace(_customCategory) ? "未分类" : _customCategory.Trim();
        else
            category = string.IsNullOrWhiteSpace(_newDpCategory) ? "未分类" : _newDpCategory.Trim();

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

# ---------- 10. 清理并构建 ----------
Write-Host ">>> 清理缓存..." -ForegroundColor Cyan
Get-ChildItem -Recurse -Directory -Filter "bin" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem -Recurse -Directory -Filter "obj" -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path ".vs") { Remove-Item ".vs" -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) {
    throw "构建失败，请查看上面的错误信息"
}

# ---------- 11. 生成并应用 EF 迁移 ----------
Write-Host ">>> 生成并应用 EF 迁移..." -ForegroundColor Cyan
$migDir = "ModbusPlatform.Infrastructure/Migrations"
$existing = Get-ChildItem $migDir -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "AddDataPointMeta" }
if ($existing) {
    Write-Host "已有 AddDataPointMeta 迁移，跳过 migrations add" -ForegroundColor Yellow
} else {
    dotnet ef migrations add AddDataPointMeta --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
    if ($LASTEXITCODE -ne 0) { throw "migrations add 失败" }
}

dotnet ef database update --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
if ($LASTEXITCODE -ne 0) { throw "database update 失败" }

# ---------- 12. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "feat(modbus): import EMS MODBUS data from Excel with bit-packed bools and unit/remark metadata"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3