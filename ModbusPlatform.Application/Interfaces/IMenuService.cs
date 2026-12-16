using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using ModbusPlatform.Domain.Entities;

namespace ModbusPlatform.Application.Interfaces
{
    public interface IMenuService
    {
        Task<List<AppMenu>> GetMenusForUserAsync(Guid userId);
        Task<List<AppMenu>> GetAllMenusAsync();
    }
}
