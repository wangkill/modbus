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
