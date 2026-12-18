# ============================================================
# 寄存器地址直接使用表格 AMS 列（40001 起），引擎内部自动转协议偏移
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

# ---------- 1. 地址转换工具 ----------
Write-File "ModbusPlatform.Infrastructure/Modbus/ModbusAddressHelper.cs" @'
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public static class ModbusAddressHelper
    {
        /// <summary>
        /// 将界面/表格中的 AMS 地址（40001 起）转换为 Modbus 协议 PDU 偏移（0 起）。
        /// 小于 40001 的已有手动点位保持原值不变。
        /// </summary>
        public static ushort ToProtocolAddress(ModbusRegisterType type, ushort address)
        {
            switch (type)
            {
                case ModbusRegisterType.HoldingRegister:
                    return address >= 40001 ? (ushort)(address - 40001) : address;

                case ModbusRegisterType.InputRegister:
                    return address >= 30001 && address <= 39999 ? (ushort)(address - 30001) : address;

                default:
                    return address;
            }
        }
    }
}
'@

# ---------- 2. ModbusServerEndpoint：读写均走地址转换 ----------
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
                    var addr = ModbusAddressHelper.ToProtocolAddress(dp.RegisterType, dp.Address);

                    switch (dp.RegisterType)
                    {
                        case ModbusRegisterType.HoldingRegister:
                            store.HoldingRegisters.WritePoints(addr, new ushort[len]);
                            break;
                        case ModbusRegisterType.InputRegister:
                            store.InputRegisters.WritePoints(addr, new ushort[len]);
                            break;
                        case ModbusRegisterType.Coil:
                            store.CoilDiscretes.WritePoints(addr, new bool[len]);
                            break;
                        case ModbusRegisterType.DiscreteInput:
                            store.CoilInputs.WritePoints(addr, new bool[len]);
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
                var addr = ModbusAddressHelper.ToProtocolAddress(dp.RegisterType, dp.Address);

                switch (dp.RegisterType)
                {
                    case ModbusRegisterType.HoldingRegister:
                    {
                        var regs = store.HoldingRegisters.ReadPoints(addr, len);
                        return ModbusValueConverter.Convert(regs, dp);
                    }
                    case ModbusRegisterType.InputRegister:
                    {
                        var regs = store.InputRegisters.ReadPoints(addr, len);
                        return ModbusValueConverter.Convert(regs, dp);
                    }
                    case ModbusRegisterType.Coil:
                    {
                        var coils = store.CoilDiscretes.ReadPoints(addr, len);
                        return coils != null && coils.Length > 0 ? (object)coils[0] : null;
                    }
                    case ModbusRegisterType.DiscreteInput:
                    {
                        var inputs = store.CoilInputs.ReadPoints(addr, len);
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
                var protocolAddress = ModbusAddressHelper.ToProtocolAddress(ModbusRegisterType.HoldingRegister, address);
                store.HoldingRegisters.WritePoints(protocolAddress, new[] { value });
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
                var protocolAddress = ModbusAddressHelper.ToProtocolAddress(ModbusRegisterType.HoldingRegister, address);
                var regs = store.HoldingRegisters.ReadPoints(protocolAddress, 1);
                ushort current = regs != null && regs.Length > 0 ? regs[0] : (ushort)0;

                if (value)
                    current |= (ushort)(1 << bitOffset);
                else
                    current &= (ushort)~(1 << bitOffset);

                store.HoldingRegisters.WritePoints(protocolAddress, new[] { current });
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
                var protocolAddress = ModbusAddressHelper.ToProtocolAddress(ModbusRegisterType.Coil, address);
                store.CoilDiscretes.WritePoints(protocolAddress, new[] { value });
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

# ---------- 3. ModbusMasterEndpoint：读取也走地址转换 ----------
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
                            System.Console.WriteLine($"[ModbusMaster] Read '{dp.Name}' failed: {ex.Message}");
                            DisposeConnection();
                            break;
                        }
                    }
                }
                catch (Exception ex)
                {
                    System.Console.WriteLine($"[ModbusMaster] '{_service.Name}' connection failed: {ex.Message}");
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
                    throw new NotSupportedException($"Master transport '{_service.TransportType}' is not supported.");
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

                System.Console.WriteLine($"[ModbusMaster] '{_service.Name}' connected to {host}:{port}");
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

                System.Console.WriteLine($"[ModbusMaster] '{_service.Name}' opened {_service.SerialPortName}");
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
            var addr = ModbusAddressHelper.ToProtocolAddress(dp.RegisterType, dp.Address);

            switch (dp.RegisterType)
            {
                case ModbusRegisterType.Coil:
                {
                    var values = _master.ReadCoils(unitId, addr, 1);
                    if (values.Length > 0)
                        _store.Set(dp.Id, values[0]);
                    break;
                }

                case ModbusRegisterType.DiscreteInput:
                {
                    var values = _master.ReadInputs(unitId, addr, 1);
                    if (values.Length > 0)
                        _store.Set(dp.Id, values[0]);
                    break;
                }

                case ModbusRegisterType.HoldingRegister:
                {
                    var count = GetRegisterCount(dp.DataType);
                    var registers = _master.ReadHoldingRegisters(unitId, addr, count);
                    _store.Set(dp.Id, ModbusValueConverter.Convert(registers, dp));
                    break;
                }

                case ModbusRegisterType.InputRegister:
                {
                    var count = GetRegisterCount(dp.DataType);
                    var registers = _master.ReadInputRegisters(unitId, addr, count);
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

# ---------- 4. EmsModbusSeeder：地址直接用 AMS 列数值，并自动升级旧数据 ----------
Write-File "ModbusPlatform.Infrastructure/Persistence/EmsModbusSeeder.cs" @'
using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Persistence
{
    public static class EmsModbusSeeder
    {
        public static void Seed(AppDbContext db)
        {
            const string serviceName = "EMS-Server-TCP";

            var existing = db.ModbusServices
                .Include(s => s.DataPoints)
                .FirstOrDefault(s => s.Name == serviceName);

            if (existing != null)
            {
                // 旧版本地址是 0 起（40001-40001=0），检测到旧数据则删除重建为 AMS 地址
                var firstPoint = existing.DataPoints.FirstOrDefault(p => p.Name == "心跳（左舷）");
                if (firstPoint != null && firstPoint.Address < 40001)
                {
                    db.ModbusServices.Remove(existing);
                    db.SaveChanges();
                }
                else
                {
                    return;
                }
            }

            var service = new ModbusService
            {
                Name = serviceName,
                Category = "储能EMS",
                Description = "根据 MODBUS数据.xlsx 导入的 EMS Modbus TCP 服务（地址直接对应 AMS 列 40001 起）",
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

            System.Console.WriteLine($"[EmsModbusSeeder] 已创建 {serviceName}，共导入 {points.Count} 个数据点（地址为 AMS 40001+）");
        }

        private static List<ModbusDataPoint> BuildAllDataPoints()
        {
            var list = new List<ModbusDataPoint>();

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
                    Address = (ushort)ams,
                    Length = 1,
                    DataType = dataType,
                    ByteOrder = ModbusByteOrder.BigEndian,
                    Remark = remark,
                    Description = remark
                });
            }

            void AddBoolPack(string category, int ams, params string[] names)
            {
                for (int i = 0; i < names.Length; i++)
                {
                    list.Add(new ModbusDataPoint
                    {
                        Name = names[i],
                        Category = category,
                        RegisterType = ModbusRegisterType.HoldingRegister,
                        Address = (ushort)ams,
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
                    $"{prefix}直流母排电压高报警", $"{prefix}直流母排电压低报警",
                    $"{prefix}直流母排绝缘低报警", $"{prefix}直流母排预充失败报警",
                    $"{prefix}配电板综合故障", $"{prefix}电池进线断路器状态",
                    $"{prefix}电池进线熔断器动作", $"{prefix}箱式电源柜本地/远程",
                    $"{prefix}电池进线断路器急停", $"{prefix}EMS AC220V电源丢失报警",
                    $"{prefix}EMS DC24V电源丢失报警", $"{prefix}EMS 冗余电源模块报警",
                    $"{prefix}能量管理系统故障"
                );

                var dType = isSecond ? ModbusDataType.UInt16 : ModbusDataType.Int16;
                AddNumber($"{prefix}直流母排", $"{prefix}直流母排电压", dType, "V", 0.1, baseAms + 1);
                AddNumber($"{prefix}直流母排", $"{prefix}直流母排功率", dType, "kW", 0.1, baseAms + 2);

                int invBase = isSecond ? 40033 : 40010;
                AddBoolPack($"{prefix}日用逆变器", invBase,
                    $"{prefix}日用逆变器运行", $"{prefix}日用逆变器急停",
                    $"{prefix}日用逆变器警告", $"{prefix}日用逆变器故障",
                    $"{prefix}日用逆变器快熔故障", $"{prefix}日用逆变器直流侧电压低报警",
                    $"{prefix}日用逆变器过载报警", $"{prefix}日用逆变器通讯故障报警",
                    $"{prefix}日用逆变器电抗器温度高预警", $"{prefix}日用逆变器冷却风机故障",
                    $"{prefix}日用逆变器隔离变压器原边断路器合/分闸状态",
                    $"{prefix}日用逆变器隔离变压器副边断路器合/分闸状态",
                    $"{prefix}日用逆变器启动失败报警", $"{prefix}日用逆变器预充失败报警",
                    $"{prefix}日用逆变器放电指示", $"{prefix}日用逆变器充电指示"
                );
                AddBoolPack($"{prefix}日用逆变器", invBase + 1,
                    $"{prefix}日用逆变器功率器件温度高预警", $"{prefix}日用逆变器预充磁故障",
                    $"{prefix}日用逆变器功率器件温度高报警", $"{prefix}日用逆变器功率器件温度高故障"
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
                    $"{prefix}推进系统报警", $"{prefix}推进变频器通讯故障",
                    $"{prefix}推进变频器故障", $"{prefix}推进急停",
                    $"{prefix}推进熔断器故障", $"{prefix}推进主断路器异常脱扣",
                    $"{prefix}推进母排欠压", $"{prefix}推进电机DE温度过高故障",
                    $"{prefix}推进电机NDE温度过高故障", $"{prefix}推进电机U相绕组温度过高故障",
                    $"{prefix}推进电机V相绕组温度过高故障", $"{prefix}推进电机W相绕组温度过高故障",
                    $"{prefix}推进电机推力轴承温度过高故障", $"{prefix}推进变频器模块温度过高故障",
                    $"{prefix}推进电机过流故障（超150%）", $"{prefix}推进电机超速故障"
                );
                AddBoolPack($"{prefix}推进系统", propBase + 1,
                    $"{prefix}推进一级功率限制", $"{prefix}推进二级功率限制",
                    $"{prefix}推进降速越控报警", $"{prefix}推进停机越控报警"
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

            AddBoolPack("直流配电板水冷柜", 40050,
                "直流母联隔离开关闭合状态", "水冷装置综合故障", "水冷装置冷却介质泄露",
                "水冷装置供液流量低", "水冷装置供液温度高", "水冷装置回液压力低",
                "水冷装置主泵电机故障", "水冷装置备泵电机故障", "水冷装置泵主电源故障",
                "水冷装置泵备用电源故障", "1#冷却水总用泵故障", "1#冷却水总用泵运行反馈",
                "1#冷却水总用泵过载反馈", "2#冷却水总用泵故障", "2#冷却水总用泵运行反馈",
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

# ---------- 5. 更新 ServiceDetail.razor 地址列标题与占位符 ----------
$detailFile = "ModbusPlatform.Web/Pages/ServiceDetail.razor"
if (Test-Path $detailFile) {
    $c = Get-Content $detailFile -Raw -Encoding UTF8
    $c = $c -replace '<th style="width: 80px;">地址</th>', '<th style="width: 115px;">寄存器地址(AMS)</th>'
    $c = $c -replace 'placeholder="地址"', 'placeholder="地址(如40001)"'
    Set-Content -Path $detailFile -Value $c -Encoding UTF8
    Write-Host "ServiceDetail.razor 地址列已更新" -ForegroundColor Green
}

# ---------- 6. 更新 Monitor.razor 地址列标题 ----------
$monitorFile = "ModbusPlatform.Web/Pages/Monitor.razor"
if (Test-Path $monitorFile) {
    $c = Get-Content $monitorFile -Raw -Encoding UTF8
    $c = $c -replace '<th style="width: 90px;">地址</th>', '<th style="width: 115px;">寄存器地址(AMS)</th>'
    Set-Content -Path $monitorFile -Value $c -Encoding UTF8
    Write-Host "Monitor.razor 地址列已更新" -ForegroundColor Green
}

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

# ---------- 8. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "feat(modbus): store AMS register address (40001+) directly and translate to PDU offset at runtime"
$cur = (git branch --show-current).Trim()
git push origin $cur

Write-Host ">>> 完成，已推送到 origin/$cur" -ForegroundColor Green
git log --oneline -n 3