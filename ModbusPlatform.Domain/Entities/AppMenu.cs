using System;
using System.Collections.Generic;

namespace ModbusPlatform.Domain.Entities
{
    public class AppMenu
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public string Name { get; set; }
        public string Icon { get; set; }
        public string Path { get; set; }
        public Guid? ParentId { get; set; }
        public int SortOrder { get; set; } = 0;
        public bool Visible { get; set; } = true;

        public AppMenu Parent { get; set; }
        public ICollection<AppMenu> Children { get; set; } = new List<AppMenu>();
        public ICollection<RoleMenu> RoleMenus { get; set; } = new List<RoleMenu>();
    }
}
