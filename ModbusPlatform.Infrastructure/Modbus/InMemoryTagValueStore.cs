using System;
using System.Collections.Concurrent;
using ModbusPlatform.Application.Interfaces;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public class InMemoryTagValueStore : ITagValueStore
    {
        private readonly ConcurrentDictionary<Guid, object> _values = new ConcurrentDictionary<Guid, object>();

        public void Set(Guid dataPointId, object value)
        {
            _values[dataPointId] = value;
        }

        public object Get(Guid dataPointId)
        {
            _values.TryGetValue(dataPointId, out var v);
            return v;
        }

        public bool TryGet(Guid dataPointId, out object value)
        {
            return _values.TryGetValue(dataPointId, out value);
        }
    }
}
