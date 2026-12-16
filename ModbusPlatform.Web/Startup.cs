using System;
using System.Linq;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using ModbusPlatform.Application.Interfaces;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;
using ModbusPlatform.Infrastructure.Modbus;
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

            services.AddSingleton<ITagValueStore, InMemoryTagValueStore>();
            services.AddSingleton<IModbusRuntimeManager, ModbusRuntimeManager>();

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

            using (var scope = app.ApplicationServices.CreateScope())
            {
                var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
                SeedData(db);
            }

            _ = Task.Run(async () => await AutoStartServicesAsync(app.ApplicationServices));
        }

        private static void SeedData(AppDbContext db)
        {
            if (!db.ModbusServices.Any(x => x.Name == "Demo-Server-TCP"))
            {
                var service = new ModbusService
                {
                    Name = "Demo-Server-TCP",
                    Description = "Auto-created demo Modbus TCP server",
                    Role = ModbusRole.Server,
                    TransportType = ModbusTransportType.Tcp,
                    Host = "127.0.0.1",
                    Port = 5020,
                    UnitId = 1,
                    Enabled = true
                };

                var unit = new ModbusUnit { UnitId = 1, Description = "Default Unit" };
                service.Units.Add(unit);

                var dp = new ModbusDataPoint
                {
                    Name = "HR-100",
                    RegisterType = ModbusRegisterType.HoldingRegister,
                    Address = 100,
                    Length = 1,
                    DataType = ModbusDataType.UInt16,
                    Scale = 1,
                    Offset = 0,
                    ReadOnly = false
                };

                dp.Service = service;
                dp.Unit = unit;
                unit.DataPoints.Add(dp);
                service.DataPoints.Add(dp);

                db.ModbusServices.Add(service);
                db.SaveChanges();
            }

            if (!db.ModbusServices.Any(x => x.Name == "Demo-Master-TCP"))
            {
                var master = new ModbusService
                {
                    Name = "Demo-Master-TCP",
                    Description = "Auto-created demo Modbus TCP master",
                    Role = ModbusRole.Master,
                    TransportType = ModbusTransportType.Tcp,
                    Host = "127.0.0.1",
                    Port = 5020,
                    UnitId = 1,
                    PollingIntervalMs = 1000,
                    Enabled = true
                };

                var dp = new ModbusDataPoint
                {
                    Name = "Master-HR-100",
                    RegisterType = ModbusRegisterType.HoldingRegister,
                    Address = 100,
                    Length = 1,
                    DataType = ModbusDataType.UInt16,
                    Scale = 1,
                    Offset = 0,
                    ReadOnly = true
                };

                dp.Service = master;
                master.DataPoints.Add(dp);

                db.ModbusServices.Add(master);
                db.SaveChanges();
            }
        }

        private static async Task AutoStartServicesAsync(IServiceProvider sp)
        {
            try
            {
                using var scope = sp.CreateScope();
                var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
                var mgr = sp.GetRequiredService<IModbusRuntimeManager>();

                var services = db.ModbusServices
                    .Where(s => s.Enabled)
                    .ToList();

                foreach (var s in services)
                {
                    try
                    {
                        await mgr.StartAsync(s.Id);
                        Console.WriteLine($"[AutoStart] Started: {s.Name} ({s.Role}/{s.TransportType})");
                    }
                    catch (Exception ex)
                    {
                        Console.WriteLine($"[AutoStart] Failed to start {s.Name}: {ex.Message}");
                    }
                }
            }
            catch (Exception ex)
            {
                Console.WriteLine($"[AutoStart] Error: {ex.Message}");
            }
        }
    }
}
