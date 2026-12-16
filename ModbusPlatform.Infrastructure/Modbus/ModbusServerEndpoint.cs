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
