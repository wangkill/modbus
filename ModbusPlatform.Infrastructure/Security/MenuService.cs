using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Infrastructure.Persistence;

namespace ModbusPlatform.Infrastructure.Security
{
    public class MenuService : IMenuService
    {
        private readonly IDbContextFactory<AppDbContext> _dbFactory;

        public MenuService(IDbContextFactory<AppDbContext> dbFactory)
        {
            _dbFactory = dbFactory;
        }

        public async Task<List<AppMenu>> GetMenusForUserAsync(Guid userId)
        {
            using var db = _dbFactory.CreateDbContext();

            var roleIds = await db.UserRoles
                .Where(ur => ur.UserId == userId)
                .Select(ur => ur.RoleId)
                .ToListAsync();

            var menuIds = await db.RoleMenus
                .Where(rm => roleIds.Contains(rm.RoleId))
                .Select(rm => rm.MenuId)
                .Distinct()
                .ToListAsync();

            var all = await db.AppMenus
                .Where(m => m.Visible)
                .OrderBy(m => m.SortOrder)
                .ToListAsync();

            var allowed = all.Where(m => menuIds.Contains(m.Id)).ToList();
            return BuildTree(allowed, null);
        }

        public async Task<List<AppMenu>> GetAllMenusAsync()
        {
            using var db = _dbFactory.CreateDbContext();
            var all = await db.AppMenus.OrderBy(m => m.SortOrder).ToListAsync();
            return BuildTree(all, null);
        }

        private List<AppMenu> BuildTree(List<AppMenu> all, Guid? parentId)
        {
            var result = new List<AppMenu>();
            foreach (var m in all.Where(x => x.ParentId == parentId).OrderBy(x => x.SortOrder))
            {
                m.Children = BuildTree(all, m.Id);
                result.Add(m);
            }
            return result;
        }
    }
}
