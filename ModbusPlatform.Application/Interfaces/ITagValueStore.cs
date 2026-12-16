using System;

namespace ModbusPlatform.Application.Interfaces
{
    public interface ITagValueStore
    {
        void Set(Guid dataPointId, object value);
        object Get(Guid dataPointId);
        bool TryGet(Guid dataPointId, out object value);
    }
}
