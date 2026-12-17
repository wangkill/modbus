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
