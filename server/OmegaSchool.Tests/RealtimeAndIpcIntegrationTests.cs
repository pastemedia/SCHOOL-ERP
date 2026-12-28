using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http.Connections;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.SignalR.Client;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Infrastructure.Persistence;
using Testcontainers.PostgreSql;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Integration")]
public sealed class RealtimeAndIpcIntegrationTests : IAsyncLifetime
{
    private PostgreSqlContainer _pg = null!;
    private WebApplicationFactory<ApiAssemblyMarker> _factory = null!;
    private HttpClient _client = null!;
    private const string BootstrapToken = "RT_IPC_BOOTSTRAP_TOKEN_2026";
    private string _dataDir = string.Empty;

    public async Task InitializeAsync()
    {
        _dataDir = Path.Combine(Path.GetTempPath(), $"omega-rt-data-{Guid.NewGuid():N}");
        Directory.CreateDirectory(_dataDir);

        var pgMajor = DetectPgClientMajorVersion();
        _pg = new PostgreSqlBuilder($"postgres:{pgMajor}-alpine")
            .WithDatabase("omega_school_rt_test")
            .WithUsername("postgres")
            .WithPassword("postgres")
            .Build();

        await _pg.StartAsync();

        _factory = new WebApplicationFactory<ApiAssemblyMarker>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.UseSetting("ConnectionStrings:Default", _pg.GetConnectionString());
            builder.UseSetting("Omega:DataDir", _dataDir);
            builder.UseSetting("Omega:BootstrapToken", BootstrapToken);
            builder.UseSetting("Omega:AllowNonLoopbackBootstrapForTests", "true");
            builder.UseSetting("Omega:DisableBackgroundWorkers", "true");
            builder.UseSetting("Jwt:SigningKey", "RealtimeAndIpcIntegrationTestSigningKey_Min48Chars!");
        });

        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            await db.Database.MigrateAsync();
        }

        _client = _factory.CreateClient();
    }

    public async Task DisposeAsync()
    {
        _client.Dispose();
        await _factory.DisposeAsync();
        await _pg.DisposeAsync();
        if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true);
    }

    private static int DetectPgClientMajorVersion()
    {
        try
        {
            var psi = new System.Diagnostics.ProcessStartInfo
            {
                FileName = OperatingSystem.IsWindows() ? "pg_dump.exe" : "pg_dump",
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            psi.ArgumentList.Add("--version");
            using var proc = System.Diagnostics.Process.Start(psi);
            if (proc is null) return 16;
            var output = proc.StandardOutput.ReadToEnd();
            proc.WaitForExit(5000);
            var match = System.Text.RegularExpressions.Regex.Match(output, @"(\d+)\.\d+");
            if (match.Success && int.TryParse(match.Groups[1].Value, out var major) && major >= 14)
            {
                return major;
            }
        }
        catch { /* fallback to PostgreSQL 16 */ }
        return 16;
    }

    [Fact]
    public async Task SignalR_RejectsUnauthenticated_BroadcastsLiveNotice_And_LocalIpcReturnsRedactedDiagnostics()
    {
        // 1. Unauthenticated SignalR connection must be rejected
        await using (var unauthConn = new HubConnectionBuilder()
            .WithUrl(new Uri(_client.BaseAddress!, "/hubs/school"), opts =>
            {
                opts.HttpMessageHandlerFactory = _ => _factory.Server.CreateHandler();
                opts.Transports = HttpTransportType.LongPolling;
            })
            .Build())
        {
            var ex = await Assert.ThrowsAnyAsync<Exception>(() => unauthConn.StartAsync());
            if (ex is HttpRequestException hre)
            {
                Assert.Equal(HttpStatusCode.Unauthorized, hre.StatusCode);
            }
        }

        // 2. Bootstrap school & connect authenticated SignalR client
        var boot = await _client.PostAsJsonAsync("/api/v1/bootstrap", new
        {
            bootstrapToken = BootstrapToken,
            schoolName = "Omega Realtime Test School",
            board = "BSEM",
            city = "Imphal",
            state = "Manipur",
            academicYearCode = "2026-27",
            academicYearStart = "2026-04-01",
            academicYearEnd = "2027-03-31",
            defaultLanguage = "en",
            adminFullName = "Realtime Admin",
            adminEmail = "rtadmin@omega.test",
            adminPassword = "Password123"
        });
        boot.EnsureSuccessStatusCode();
        var bootJson = await boot.Content.ReadFromJsonAsync<JsonElement>();
        var adminToken = bootJson.GetProperty("accessToken").GetString()!;
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", adminToken);

        var receivedNotice = new TaskCompletionSource<JsonElement>(TaskCreationOptions.RunContinuationsAsynchronously);
        await using var conn = new HubConnectionBuilder()
            .WithUrl(new Uri(_client.BaseAddress!, $"/hubs/school?access_token={Uri.EscapeDataString(adminToken)}"), opts =>
            {
                opts.HttpMessageHandlerFactory = _ => _factory.Server.CreateHandler();
                opts.Transports = HttpTransportType.LongPolling;
            })
            .Build();

        conn.On<JsonElement>(SchoolHubEvents.NoticePublished, payload => receivedNotice.TrySetResult(payload));
        await conn.StartAsync();

        try
        {
            // 3. Post a notice and confirm live NoticePublished broadcast arrives
            var noticeResp = await _client.PostAsJsonAsync("/api/v1/notices", new
            {
                title = "Live Broadcast Drill",
                body = "School assembly at 08:30 AM.",
                priority = "High",
                targetType = "School"
            });
            Assert.Equal(HttpStatusCode.Created, noticeResp.StatusCode);

            var broadcast = await receivedNotice.Task.WaitAsync(TimeSpan.FromSeconds(5));
            // School-wide wake-ups must not disclose titles before the client verifies notice consent.
            Assert.Equal("New notice", broadcast.GetProperty("title").GetString());
            Assert.DoesNotContain("Live Broadcast Drill", broadcast.GetRawText());
            Assert.False(string.IsNullOrWhiteSpace(broadcast.GetProperty("noticeId").GetString()));
        }
        finally
        {
            await conn.StopAsync();
        }

        // 4. LocalIpcServer status & redacted diagnostics commands
        var ipc = new LocalIpcServer(
            _factory.Services.GetRequiredService<IServiceScopeFactory>(),
            NullLogger<LocalIpcServer>.Instance);

        var statusJson = JsonDocument.Parse(await ipc.HandleCommandAsync("{\"command\":\"status\"}", CancellationToken.None)).RootElement;
        Assert.True(statusJson.GetProperty("dbConnected").GetBoolean());
        var state = statusJson.GetProperty("state").GetString();
        Assert.True(state is "Normal" or "Degraded", $"Unexpected IPC state: {state}");

        var diagJson = JsonDocument.Parse(await ipc.HandleCommandAsync("{\"command\":\"diagnostics-redacted\"}", CancellationToken.None)).RootElement;
        Assert.True(diagJson.GetProperty("redacted").GetBoolean());
        Assert.Equal("OmegaSchool.Api", diagJson.GetProperty("component").GetString());
        Assert.True(diagJson.GetProperty("dbConnected").GetBoolean());
    }
}
