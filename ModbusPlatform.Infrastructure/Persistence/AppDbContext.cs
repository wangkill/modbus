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

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            base.OnModelCreating(modelBuilder);

            modelBuilder.Entity<ModbusService>(e =>
            {
                e.HasKey(x => x.Id);
                e.Property(x => x.Name).IsRequired().HasMaxLength(200);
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
                e.Property(x => x.Description).HasMaxLength(1000);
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
        }
    }
}
