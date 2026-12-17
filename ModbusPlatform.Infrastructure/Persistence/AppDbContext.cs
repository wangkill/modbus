using Microsoft.EntityFrameworkCore;
using ModbusPlatform.Domain.Entities;

namespace ModbusPlatform.Infrastructure.Persistence
{
    public class AppDbContext : DbContext
    {
        public AppDbContext(DbContextOptions<AppDbContext> options) : base(options) { }

        public DbSet<ModbusService> ModbusServices { get; set; }
        public DbSet<ModbusUnit> ModbusUnits { get; set; }
        public DbSet<ModbusDataPoint> ModbusDataPoints { get; set; }

        public DbSet<AppUser> AppUsers { get; set; }
        public DbSet<AppRole> AppRoles { get; set; }
        public DbSet<AppMenu> AppMenus { get; set; }
        public DbSet<UserRole> UserRoles { get; set; }
        public DbSet<RoleMenu> RoleMenus { get; set; }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            base.OnModelCreating(modelBuilder);

            modelBuilder.Entity<ModbusService>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(200);
                e.Property(x => x.Category).HasMaxLength(100);
                e.Property(x => x.Description).HasMaxLength(1000);
                e.Property(x => x.Host).HasMaxLength(200);
                e.Property(x => x.SerialPortName).HasMaxLength(50);
                e.HasIndex(x => x.Name);
            });

            modelBuilder.Entity<ModbusUnit>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Description).HasMaxLength(500);
                e.HasOne(x => x.Service)
                    .WithMany(s => s.Units)
                    .HasForeignKey(x => x.ServiceId)
                    .OnDelete(DeleteBehavior.Cascade);
                e.HasIndex(x => new { x.ServiceId, x.UnitId }).IsUnique();
            });

            modelBuilder.Entity<ModbusDataPoint>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(200);
                e.Property(x => x.Category).HasMaxLength(100);
                e.Property(x => x.Description).HasMaxLength(1000);
                e.Property(x => x.UnitName).HasMaxLength(50);
                e.Property(x => x.Remark).HasMaxLength(500);
                e.HasOne(x => x.Service)
                    .WithMany(s => s.DataPoints)
                    .HasForeignKey(x => x.ServiceId)
                    .OnDelete(DeleteBehavior.Cascade);
                e.HasOne(x => x.Unit)
                    .WithMany(u => u.DataPoints)
                    .HasForeignKey(x => x.ModbusUnitId)
                    .OnDelete(DeleteBehavior.Cascade);
                e.HasIndex(x => new { x.ServiceId, x.Name });
            });

            modelBuilder.Entity<AppUser>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.UserName).IsRequired().HasMaxLength(100);
                e.HasIndex(x => x.UserName).IsUnique();
                e.Property(x => x.DisplayName).HasMaxLength(200);
                e.Property(x => x.PasswordHash).IsRequired();
            });

            modelBuilder.Entity<AppRole>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(100);
                e.HasIndex(x => x.Name).IsUnique();
            });

            modelBuilder.Entity<AppMenu>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(100);
                e.Property(x => x.Icon).HasMaxLength(100);
                e.Property(x => x.Path).HasMaxLength(200);
                e.HasOne(x => x.Parent)
                    .WithMany(x => x.Children)
                    .HasForeignKey(x => x.ParentId)
                    .OnDelete(DeleteBehavior.Restrict);
            });

            modelBuilder.Entity<UserRole>(e =>
            {
                e.HasKey(x => new { x.UserId, x.RoleId });
                e.HasOne(x => x.User).WithMany(x => x.UserRoles).HasForeignKey(x => x.UserId);
                e.HasOne(x => x.Role).WithMany(x => x.UserRoles).HasForeignKey(x => x.RoleId);
            });

            modelBuilder.Entity<RoleMenu>(e =>
            {
                e.HasKey(x => new { x.RoleId, x.MenuId });
                e.HasOne(x => x.Role).WithMany(x => x.RoleMenus).HasForeignKey(x => x.RoleId);
                e.HasOne(x => x.Menu).WithMany(x => x.RoleMenus).HasForeignKey(x => x.MenuId);
            });
        }
    }
}
