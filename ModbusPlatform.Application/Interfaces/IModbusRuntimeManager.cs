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
