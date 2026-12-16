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
