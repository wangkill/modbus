using System;

namespace ModbusPlatform.Domain.Entities
{
    public class RoleMenu
    {
        public Guid RoleId { get; set; }
        public Guid MenuId { get; set; }

        public AppRole Role { get; set; }
        public AppMenu Menu { get; set; }
    }
}
