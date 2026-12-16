# ============================================================
# 阶段 0 + 阶段 1 一键脚本
# 使用前：把 $RemoteUrl 改成你的空仓库地址
# 保存为 UTF-8 with BOM
# ============================================================

$ErrorActionPreference = "Stop"

# >>>>> 修改这里 <<<<<
$RemoteUrl  = "https://github.com/wangkill/modbus.git"
$BranchName = "main"
# >>>>>>>>>>>>>>>>>>

# ---------- 1. Git 初始化 ----------
if (!(Test-Path ".git")) {
    git init
    git checkout -b $BranchName
} else {
    $cur = git branch --show-current
    if ($cur -ne $BranchName) { git checkout -b $BranchName }
}

$remotes = git remote 2>$null
if ($remotes -notcontains "origin") {
    git remote add origin $RemoteUrl
} else {
    git remote set-url origin $RemoteUrl
}

# ---------- 2. 写文件工具函数 ----------
function Write-File($path, $content) {
    $dir = Split-Path $path -Parent
    if ($dir -and !(Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Set-Content -Path $path -Value $content -Encoding UTF8
}

# ---------- 3. .gitignore ----------
Write-File ".gitignore" @'
bin/
obj/
*.user
*.suo
.vs/
*.db
*.db-shm
*.db-wal
Logs/
'@

# ---------- 4. Domain 枚举 ----------
Write-File "ModbusPlatform.Domain/Enums/ModbusRole.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum ModbusRole
    {
        Server = 0,
        Master = 1
    }
}
'@

Write-File "ModbusPlatform.Domain/Enums/ModbusTransportType.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum ModbusTransportType
    {
        Tcp = 0,
        Rtu = 1,
        RtuOverTcp = 2,
        Udp = 3
    }
}
'@

Write-File "ModbusPlatform.Domain/Enums/ModbusRegisterType.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum ModbusRegisterType
    {
        HoldingRegister = 0,
        InputRegister = 1,
        Coil = 2,
        DiscreteInput = 3
    }
}
'@

Write-File "ModbusPlatform.Domain/Enums/ModbusDataType.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum ModbusDataType
    {
        Bool = 0,
        UInt16 = 1,
        Int16 = 2,
        UInt32 = 3,
        Int32 = 4,
        Float = 5,
        Double = 6
    }
}
'@

Write-File "ModbusPlatform.Domain/Enums/ModbusByteOrder.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum ModbusByteOrder
    {
        BigEndian = 0,
        BigEndianByteSwap = 1,
        LittleEndian = 2,
        LittleEndianByteSwap = 3
    }
}
'@

Write-File "ModbusPlatform.Domain/Enums/SerialParity.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum SerialParity
    {
        None = 0,
        Odd = 1,
        Even = 2
    }
}
'@

Write-File "ModbusPlatform.Domain/Enums/SerialStopBits.cs" @'
namespace ModbusPlatform.Domain.Enums
{
    public enum SerialStopBits
    {
        One = 1,
        Two = 2
    }
}
'@

# ---------- 5. Domain 实体 ----------
Write-File "ModbusPlatform.Domain/Entities/ModbusService.cs" @'
using System;
using System.Collections.Generic;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusService
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public string Name { get; set; }
        public string Description { get; set; }

        public ModbusRole Role { get; set; }
        public ModbusTransportType TransportType { get; set; }
        public bool Enabled { get; set; } = true;

        public string Host { get; set; }
        public int? Port { get; set; }

        public string SerialPortName { get; set; }
        public int? BaudRate { get; set; }
        public SerialParity? Parity { get; set; }
        public int? DataBits { get; set; }
        public SerialStopBits? StopBits { get; set; }
        public int? ReadTimeoutMs { get; set; }

        public byte UnitId { get; set; } = 1;
        public int? PollingIntervalMs { get; set; }

        public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
        public DateTime? UpdatedAt { get; set; }

        public ICollection<ModbusUnit> Units { get; set; } = new List<ModbusUnit>();
        public ICollection<ModbusDataPoint> DataPoints { get; set; } = new List<ModbusDataPoint>();
    }
}
'@

Write-File "ModbusPlatform.Domain/Entities/ModbusUnit.cs" @'
using System;
using System.Collections.Generic;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusUnit
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public Guid ServiceId { get; set; }
        public byte UnitId { get; set; }
        public string Description { get; set; }

        public ModbusService Service { get; set; }
        public ICollection<ModbusDataPoint> DataPoints { get; set; } = new List<ModbusDataPoint>();
    }
}
'@

Write-File "ModbusPlatform.Domain/Entities/ModbusDataPoint.cs" @'
using System;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Domain.Entities
{
    public class ModbusDataPoint
    {
        public Guid Id { get; set; } = Guid.NewGuid();
        public Guid ServiceId { get; set; }
        public Guid? ModbusUnitId { get; set; }

        public string Name { get; set; }
        public string Description { get; set; }

        public ModbusRegisterType RegisterType { get; set; }
        public ushort Address { get; set; }
        public ushort Length { get; set; } = 1;
        public ModbusDataType DataType { get; set; } = ModbusDataType.UInt16;
        public ModbusByteOrder ByteOrder { get; set; } = ModbusByteOrder.BigEndian;

        public double Scale { get; set; } = 1.0;
        public double Offset { get; set; } = 0.0;
        public bool ReadOnly { get; set; } = false;

        public ModbusService Service { get; set; }
        public ModbusUnit Unit { get; set; }
    }
}
'@

# ---------- 6. Infrastructure DbContext ----------
Write-File "ModbusPlatform.Infrastructure/Persistence/AppDbContext.cs" @'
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
'@

# ---------- 7. Web appsettings.json ----------
Write-File "ModbusPlatform.Web/appsettings.json" @'
{
  "ConnectionStrings": {
    "DefaultConnection": "Data Source=modbus.db"
  },
  "Logging": {
    "LogLevel": {
      "Default": "Information",
      "Microsoft": "Warning",
      "Microsoft.Hosting.Lifetime": "Information"
    }
  },
  "AllowedHosts": "*"
}
'@

# ---------- 8. Web Startup.cs ----------
Write-File "ModbusPlatform.Web/Startup.cs" @'
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using ModbusPlatform.Infrastructure.Persistence;
using ModbusPlatform.Web.Data;

namespace ModbusPlatform.Web
{
    public class Startup
    {
        public Startup(IConfiguration configuration)
        {
            Configuration = configuration;
        }

        public IConfiguration Configuration { get; }

        public void ConfigureServices(IServiceCollection services)
        {
            services.AddDbContext<AppDbContext>(options =>
                options.UseSqlite(Configuration.GetConnectionString("DefaultConnection")));

            services.AddRazorPages();
            services.AddServerSideBlazor();
            services.AddSingleton<WeatherForecastService>();
        }

        public void Configure(IApplicationBuilder app, IWebHostEnvironment env)
        {
            if (env.IsDevelopment())
            {
                app.UseDeveloperExceptionPage();
            }
            else
            {
                app.UseExceptionHandler("/Error");
                app.UseHsts();
            }

            app.UseHttpsRedirection();
            app.UseStaticFiles();

            app.UseRouting();

            app.UseEndpoints(endpoints =>
            {
                endpoints.MapBlazorHub();
                endpoints.MapFallbackToPage("/_Host");
            });
        }
    }
}
'@

# ---------- 9. NuGet 包 ----------
Write-Host ">>> 安装 NuGet 包..." -ForegroundColor Cyan
dotnet add ModbusPlatform.Infrastructure package NModbus --version 3.0.81
dotnet add ModbusPlatform.Infrastructure package NModbus.Serial --version 3.0.81
dotnet add ModbusPlatform.Infrastructure package Microsoft.EntityFrameworkCore.Sqlite --version 5.0.17
dotnet add ModbusPlatform.Infrastructure package Microsoft.EntityFrameworkCore.Design --version 5.0.17
dotnet add ModbusPlatform.Web package Microsoft.EntityFrameworkCore.Design --version 5.0.17

# ---------- 10. 构建 ----------
Write-Host ">>> 构建..." -ForegroundColor Cyan
dotnet build
if ($LASTEXITCODE -ne 0) { throw "构建失败，请检查上面的错误" }

# ---------- 11. EF 迁移 ----------
Write-Host ">>> 安装 dotnet-ef 并生成迁移..." -ForegroundColor Cyan
$efExists = Get-Command dotnet-ef -ErrorAction SilentlyContinue
if (-not $efExists) {
    dotnet tool install --global dotnet-ef --version 5.0.17
}
$env:Path = [System.Environment]::GetEnvironmentVariable("Path","User") + ";" + [System.Environment]::GetEnvironmentVariable("Path","Machine")

dotnet ef migrations add InitialCreate --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web
dotnet ef database update --project ModbusPlatform.Infrastructure --startup-project ModbusPlatform.Web

# ---------- 12. 提交并推送 ----------
Write-Host ">>> 提交并推送..." -ForegroundColor Cyan
git add .
git commit -m "feat(domain): add Modbus service/unit/datapoint models, DbContext and initial migration"
git push -u origin $BranchName

Write-Host ">>> 完成！" -ForegroundColor Green
git log --oneline