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
