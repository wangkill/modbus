using System.Threading.Tasks;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Infrastructure.Persistence;

namespace ModbusPlatform.Infrastructure.Security
{
    public class AuthService : IAuthService
    {
        private readonly IDbContextFactory<AppDbContext> _dbFactory;
        private readonly IPasswordHasher<AppUser> _hasher;

        public AuthService(IDbContextFactory<AppDbContext> dbFactory, IPasswordHasher<AppUser> hasher)
        {
            _dbFactory = dbFactory;
            _hasher = hasher;
        }

        public async Task<AppUser> ValidateUserAsync(string userName, string password)
        {
            using var db = _dbFactory.CreateDbContext();
            var user = await db.AppUsers
                .Include(u => u.UserRoles).ThenInclude(ur => ur.Role)
                .FirstOrDefaultAsync(u => u.UserName == userName && u.Enabled);

            if (user == null) return null;

            var result = _hasher.VerifyHashedPassword(user, user.PasswordHash, password);
            return result == PasswordVerificationResult.Success ? user : null;
        }
    }
}
