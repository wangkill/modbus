using System;

namespace ModbusPlatform.Domain.Entities
{
    public class UserRole
    {
        public Guid UserId { get; set; }
        public Guid RoleId { get; set; }

        public AppUser User { get; set; }
        public AppRole Role { get; set; }
    }
}
