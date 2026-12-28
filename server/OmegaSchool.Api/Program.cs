using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using OmegaSchool.Api.Endpoints;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Api.Middleware;
using OmegaSchool.Api.Security;
using OmegaSchool.Application.Common;
using OmegaSchool.Infrastructure.Identity;
using OmegaSchool.Infrastructure.Persistence;
using OmegaSchool.Infrastructure.Services;
using OmegaSchool.Worker.Backups;
using OmegaSchool.Worker.Jobs;
using OpenTelemetry.Trace;
using Serilog;

var builder = WebApplication.CreateBuilder(args);

if (OperatingSystem.IsWindows())
{
    builder.Host.UseWindowsService(options => options.ServiceName = "OmegaSchoolAPI");
}

// Structured redacted logging
builder.Host.UseSerilog((ctx, lc) => lc
    .ReadFrom.Configuration(ctx.Configuration)
    .Enrich.FromLogContext()
    .WriteTo.Console());

// Data paths & DB
var dataDir = Environment.GetEnvironmentVariable("OMEGA_DATA_DIR")
    ?? builder.Configuration["Omega:DataDir"]
    ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Omega", "SchoolERP");
Directory.CreateDirectory(dataDir);

var installed = OperatingSystem.IsWindows() && Environment.GetEnvironmentVariable("OMEGA_INSTALLED_SERVICE") == "1";
var connectionString = Environment.GetEnvironmentVariable("OMEGA_DB_CONNECTION")
    ?? builder.Configuration.GetConnectionString("Default");
if (installed)
{
    var configDir = Path.Combine(dataDir, "config");
    var protectedConnection = File.ReadAllText(Path.Combine(configDir, "database.dpapi")).Trim();
    connectionString = new CrossPlatformSecretProtector().Unprotect(protectedConnection);
    var (certificate, pin) = LanTlsCertificateManager.LoadOrCreateServerCert(configDir);
    builder.Configuration["Omega:CertPinSha256"] = pin;
    // Only the public certificate goes into the connector's origin trust file.
    File.WriteAllText(Path.Combine(configDir, "cloudflare-origin.pem"), certificate.ExportCertificatePem());
    File.WriteAllText(Path.Combine(configDir, "tls.pin"), pin);
    builder.WebHost.ConfigureKestrel(server => server.ListenAnyIP(54800, listener => listener.UseHttps(certificate)));
}
if (string.IsNullOrWhiteSpace(connectionString))
{
    if (builder.Environment.IsProduction())
    {
        throw new InvalidOperationException("ConnectionStrings:Default or OMEGA_DB_CONNECTION must be configured in Production.");
    }
    connectionString = "Host=127.0.0.1;Port=5432;Database=omega_school;Username=postgres;Password=postgres";
}

builder.Services.AddDbContext<OmegaSchoolDbContext>(o =>
    o.UseNpgsql(connectionString, n => n.MigrationsHistoryTable("__ef_migrations_history", "system")));

builder.Services.AddIdentityCore<AppUser>(opt =>
    {
        opt.Password.RequiredLength = 8;
        opt.Password.RequireDigit = true;
        opt.Password.RequireUppercase = true;
        opt.Password.RequireLowercase = true;
        opt.Password.RequireNonAlphanumeric = false;
        opt.Lockout.MaxFailedAccessAttempts = 5;
        opt.Lockout.DefaultLockoutTimeSpan = TimeSpan.FromMinutes(15);
    })
    .AddRoles<AppRole>()
    .AddEntityFrameworkStores<OmegaSchoolDbContext>()
    .AddDefaultTokenProviders();

var jwtService = new JwtTokenService(builder.Configuration, dataDir, builder.Environment.IsProduction());
builder.Services.AddSingleton(jwtService);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = jwtService.Issuer,
            ValidateAudience = true,
            ValidAudience = jwtService.Audience,
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(jwtService.SigningKeyBytes),
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromSeconds(30)
        };
        options.Events = new JwtBearerEvents
        {
            OnTokenValidated = async context =>
            {
                var principal = context.Principal!;
                var raw = principal.FindFirst("device_id")?.Value;
                var db = context.HttpContext.RequestServices.GetRequiredService<OmegaSchoolDbContext>();
                if (!int.TryParse(principal.FindFirst("account_version")?.Value ?? "0", out var version) ||
                    !Guid.TryParse(principal.FindFirst("school_id")?.Value, out var school) ||
                    !Guid.TryParse(principal.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value, out var user) ||
                    !await db.Users.AnyAsync(u => u.Id == user && u.SchoolId == school && u.IsActive &&
                        u.AccessVersion == version && (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow),
                        context.HttpContext.RequestAborted))
                {
                    context.Fail("Account changed. Sign in again.");
                    return;
                }
                if (raw == null) return;
                if (!Guid.TryParse(principal.FindFirst("session_family")?.Value, out var family) ||
                    !Guid.TryParse(raw, out var device) ||
                    !await db.PairedDevices.AsNoTracking().AnyAsync(d =>
                        d.Id == device && d.SchoolId == school && d.RevokedAtUtc == null &&
                        db.RefreshSessions.Any(s => s.FamilyId == family && s.DeviceId == device &&
                            s.UserId == user && s.SchoolId == school && s.RevokedAtUtc == null &&
                            s.ExpiresAtUtc > DateTimeOffset.UtcNow), context.HttpContext.RequestAborted))
                    context.Fail("Paired device or account no longer active.");
            },
            OnMessageReceived = context =>
            {
                var accessToken = context.Request.Query["access_token"];
                if (!string.IsNullOrEmpty(accessToken) && context.HttpContext.Request.Path.StartsWithSegments("/hubs"))
                {
                    context.Token = accessToken;
                }
                return Task.CompletedTask;
            }
        };
    });

builder.Services.AddHttpClient<RazorpayOrders>(client => client.Timeout = TimeSpan.FromSeconds(15))
    .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
builder.Services.AddHttpClient("school-integrations", c => c.Timeout = TimeSpan.FromSeconds(20))
    .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false });
builder.Services.AddAuthorization();
builder.Services.ConfigureHttpJsonOptions(o =>
    o.SerializerOptions.ReferenceHandler = System.Text.Json.Serialization.ReferenceHandler.IgnoreCycles);
builder.Services.AddHttpContextAccessor();
builder.Services.AddSignalR();
builder.Services.AddOpenApi("v1");

// Rate limiting on sensitive endpoints
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    foreach (var policy in new[] { "auth", "pairing" })
    {
        options.AddPolicy(policy, ctx =>
        {
            var ip = ctx.Connection.RemoteIpAddress;
            if (ip != null && System.Net.IPAddress.IsLoopback(ip) &&
                System.Net.IPAddress.TryParse(ctx.Request.Headers["CF-Connecting-IP"].ToString(), out var edge)) ip = edge;
            return RateLimitPartition.GetFixedWindowLimiter(ip?.ToString() ?? "local",
                _ => new FixedWindowRateLimiterOptions { PermitLimit = policy == "auth" ? 20 : 10,
                    Window = TimeSpan.FromMinutes(1), QueueLimit = 0 });
        });
    }
    options.AddFixedWindowLimiter("reports", o => { o.PermitLimit = 15; o.Window = TimeSpan.FromMinutes(1); o.QueueLimit = 0; });
    options.AddFixedWindowLimiter("uploads", o => { o.PermitLimit = 30; o.Window = TimeSpan.FromMinutes(1); o.QueueLimit = 0; });
    options.AddFixedWindowLimiter("webhooks", o => { o.PermitLimit = 60; o.Window = TimeSpan.FromMinutes(1); o.QueueLimit = 0; });
});

// Explicit CORS (configure allowed web portal origins via appsettings/env)
var allowedOrigins = builder.Configuration.GetSection("Cors:AllowedOrigins").Get<string[]>() ?? ["http://localhost:8080", "http://127.0.0.1:8080"];
builder.Services.AddCors(opt => opt.AddPolicy("OmegaPortal", p =>
    p.WithOrigins(allowedOrigins).AllowAnyHeader().AllowAnyMethod().AllowCredentials()));

// Core services
builder.Services.AddScoped<ICurrentUserContext, HttpCurrentUserContext>();
builder.Services.AddScoped<IResourceAuthorizationService, ResourceAuthorizationService>();
builder.Services.AddScoped<IAuditService, AuditService>();
builder.Services.AddScoped<IChangeFeedWriter, ChangeFeedWriter>();
builder.Services.AddScoped<INumberingService, NumberingService>();
builder.Services.AddSingleton<ISecretProtector>(_ => new CrossPlatformSecretProtector(Path.Combine(dataDir, "config", ".secret.key")));
builder.Services.AddSingleton<IAttachmentStore>(_ => new LocalAttachmentStore(Path.Combine(dataDir, "files")));
builder.Services.AddSingleton<IPdfRenderer, ChromiumPdfRenderer>();
builder.Services.AddSingleton<BackupRestoreService>();

if (!builder.Configuration.GetValue<bool>("Omega:DisableBackgroundWorkers"))
{
    builder.Services.AddHostedService<BackgroundJobDispatcher>();
    builder.Services.AddHostedService<LocalIpcServer>();
    builder.Services.AddHostedService<SchoolDeliveryWorker>();
}

builder.Services.AddOpenTelemetry()
    .WithTracing(t => t.AddAspNetCoreInstrumentation());

var app = builder.Build();
if (installed)
{
    await using var scope = app.Services.CreateAsyncScope();
    var database = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
    await database.Database.MigrateAsync();
}

app.UseMiddleware<GlobalExceptionMiddleware>();
app.Use(async (ctx, next) =>
{
    // cloudflared connects locally. Do not grant it loopback administration.
    if (ctx.Request.Headers.ContainsKey("CF-Ray") ||
        ctx.Request.Headers.ContainsKey("CF-Connecting-IP") ||
        ctx.Request.Headers.ContainsKey("X-Forwarded-For"))
    {
        var path = ctx.Request.Path;
        var pairing = path.StartsWithSegments("/api/v1/pairing");
        if (!path.StartsWithSegments("/api/v1") ||
            path.StartsWithSegments("/api/v1/access") ||
            path.StartsWithSegments("/api/v1/bootstrap") ||
            path.StartsWithSegments("/api/v1/backups") ||
            path.StartsWithSegments("/api/v1/audit-events") ||
            (pairing && !path.StartsWithSegments("/api/v1/pairing/redeem")))
        {
            ctx.Response.StatusCode = StatusCodes.Status404NotFound;
            return;
        }
        ctx.Response.Headers.CacheControl = "private, no-store";
        ctx.Items["RemoteSchoolRequest"] = true;
    }
    await next();
});
app.UseCors("OmegaPortal");
app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();
app.UseMiddleware<IdempotencyMiddleware>();

// Security headers
app.Use(async (ctx, next) =>
{
    ctx.Response.Headers["X-Content-Type-Options"] = "nosniff";
    ctx.Response.Headers["X-Frame-Options"] = "DENY";
    ctx.Response.Headers["Referrer-Policy"] = "no-referrer";
    await next();
});

if (app.Environment.IsDevelopment()
    || app.Environment.IsEnvironment("Testing")
    || app.Configuration.GetValue<bool>("Omega:ExposeOpenApi"))
{
    app.MapOpenApi("/openapi/{documentName}.json");
}
app.MapHub<SchoolHub>("/hubs/school");

app.MapAuthAndPairingEndpoints();
app.MapSchoolAndAdmissionsEndpoints();
app.MapStudentsGuardiansAttendanceEndpoints();
app.MapFeesAndFinanceEndpoints();
app.MapExamsDocsNoticesReportsSyncEndpoints();
app.MapP1OperationsEndpoints();
app.MapP1CampusAndLmsEndpoints();
app.MapCourses();
app.MapChat();
app.MapGet("/api/v1/access/delivery", async (ICurrentUserContext me, OmegaSchoolDbContext db) =>
{
    if (!me.IsInAnyRole(OmegaSchool.Domain.Identity.RoleNames.SchoolAdmin, OmegaSchool.Domain.Identity.RoleNames.Principal)) return Results.Forbid();
    return Results.Ok(await db.MessageOutboxes.Where(x => x.SchoolId == me.SchoolId).GroupBy(x => x.Status).Select(g => new { status = g.Key, count = g.Count(), oldest = g.Min(x => x.CreatedAtUtc) }).ToListAsync());
}).RequireAuthorization();
app.MapAccessManagement();
app.MapSmartboards();
app.MapClassPolls();
app.MapOffice();
app.MapIntegrations();

app.Run();

public sealed class ApiAssemblyMarker { }
