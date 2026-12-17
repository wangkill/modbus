using System;
using System.Collections.Generic;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusService
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public string Name { get; set; }
        public string Category { get; set; } = "默认分类";
        public string Description { get; set; }

        public ModbusRole Role { get; set; }
        public ModbusTransportType TransportType { get; set; }
        public bool Enabled { get; set; } = true;

        public string Host { get; set; }
        public int? Port { get; set; }

        public string SerialPortName { get; set; }
        public int? BaudRate { get; set; }
        public SerialParity? Parity { get; set; }
        public int? DataBits { get; set; }
        public SerialStopBits? StopBits { get; set; }
        public int? ReadTimeoutMs { get; set; }

        public byte UnitId { get; set; } = 1;
        public int? PollingIntervalMs { get; set; }

        public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
        public DateTime? UpdatedAt { get; set; }

        public ICollection<ModbusUnit> Units { get; set; } = new List<ModbusUnit>();
        public ICollection<ModbusDataPoint> DataPoints { get; set; } = new List<ModbusDataPoint>();
    }
}
