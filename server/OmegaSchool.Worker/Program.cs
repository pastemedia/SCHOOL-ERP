using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using OmegaSchool.Application.Common;
using OmegaSchool.Infrastructure.Persistence;
using OmegaSchool.Infrastructure.Services;
using OmegaSchool.Worker.Backups;
using OmegaSchool.Worker.Jobs;
using Serilog;

var builder = Host.CreateApplicationBuilder(args);

if (OperatingSystem.IsWindows())
{
    builder.Services.AddWindowsService(options => options.ServiceName = "OmegaSchoolWorker");
}

builder.Services.AddSerilog(cfg => cfg.WriteTo.Console());

var connectionString = builder.Configuration.GetConnectionString("Default")
    ?? Environment.GetEnvironmentVariable("OMEGA_DB_CONNECTION")
    ?? "Host=127.0.0.1;Port=5432;Database=omega_school;Username=postgres;Password=postgres";

var dataDir = Environment.GetEnvironmentVariable("OMEGA_DATA_DIR")
    ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Omega", "SchoolERP");

builder.Services.AddDbContext<OmegaSchoolDbContext>(o =>
    o.UseNpgsql(connectionString, n => n.MigrationsHistoryTable("__ef_migrations_history", "system")));
builder.Services.AddSingleton<IAttachmentStore>(_ => new LocalAttachmentStore(Path.Combine(dataDir, "files")));
builder.Services.AddSingleton<BackupRestoreService>();
builder.Services.AddHostedService<BackgroundJobDispatcher>();

await builder.Build().RunAsync();
