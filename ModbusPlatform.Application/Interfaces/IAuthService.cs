using System.Threading.Tasks;
using ModbusPlatform.Domain.Entities;

namespace ModbusPlatform.Application.Interfaces
{
    public interface IAuthService
    {
        Task<AppUser> ValidateUserAsync(string userName, string password);
    }
}
