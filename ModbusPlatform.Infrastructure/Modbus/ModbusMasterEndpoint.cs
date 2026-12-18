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
