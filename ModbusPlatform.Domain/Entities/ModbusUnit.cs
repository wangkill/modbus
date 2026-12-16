using System;
using System.Collections.Generic;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusUnit
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public Guid ServiceId { get; set; }
        public byte UnitId { get; set; }
        public string Description { get; set; }

        public ModbusService Service { get; set; }
        public ICollection<ModbusDataPoint> DataPoints { get; set; } = new List<ModbusDataPoint>();
    }
}
