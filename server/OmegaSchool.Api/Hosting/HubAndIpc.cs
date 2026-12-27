using System.IO.Pipes;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Hosting;

[Authorize]
public sealed class SchoolHub : Hub
{
    public override async Task OnConnectedAsync()
    {
        var schoolId = Context.User?.FindFirst("school_id")?.Value;
        if (!string.IsNullOrEmpty(schoolId))
        {
            await Groups.AddToGroupAsync(Context.ConnectionId, $"school:{schoolId}");
        }
        await base.OnConnectedAsync();
    }
}

public static class SchoolHubEvents
{
    public const string NoticePublished = "NoticePublished";
    public const string PaymentRecorded = "PaymentRecorded";
    public const string AttendanceUpdated = "AttendanceUpdated";
    public const string ResultsPublished = "ResultsPublished";
    public const string BackupCompleted = "BackupCompleted";
}

public static class SchoolHubExtensions
{
    public static Task BroadcastSchoolEventAsync(
        this IHubContext<SchoolHub> hub,
        Guid schoolId,
        string eventName,
        object payload,
        CancellationToken ct = default) =>
        hub.Clients.Group($"school:{schoolId}").SendAsync(eventName, payload, ct);
}

/// <summary>
/// Restricted local IPC endpoint for Omega Server Manager.
/// Uses Windows Named Pipe on Windows (with current user/admin pipe options) and Unix Domain Socket on Linux.
/// </summary>
public sealed class LocalIpcServer : BackgroundService
{
    public const string PipeName = "OmegaSchool_Control_v1";
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<LocalIpcServer> _logger;
    private readonly DateTimeOffset _startedAtUtc = DateTimeOffset.UtcNow;

    public LocalIpcServer(IServiceScopeFactory scopeFactory, ILogger<LocalIpcServer> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (OperatingSystem.IsWindows())
        {
            await RunWindowsNamedPipeLoopAsync(stoppingToken);
        }
        else
        {
            await RunUnixSocketLoopAsync(stoppingToken);
        }
    }

    private async Task RunWindowsNamedPipeLoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                await using var server = new NamedPipeServerStream(
                    PipeName,
                    PipeDirection.InOut,
                    maxNumberOfServerInstances: 4,
                    PipeTransmissionMode.Byte,
                    PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);

                await server.WaitForConnectionAsync(ct);
                using var reader = new StreamReader(server, Encoding.UTF8, leaveOpen: true);
                await using var writer = new StreamWriter(server, Encoding.UTF8, leaveOpen: true) { AutoFlush = true };

                var line = await reader.ReadLineAsync(ct);
                var response = await HandleCommandAsync(line ?? string.Empty, ct);
                await writer.WriteLineAsync(response);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested) { break; }
            catch (Exception ex)
            {
                _logger.LogDebug(ex, "Local IPC named pipe error.");
                await Task.Delay(500, ct);
            }
        }
    }

    private async Task RunUnixSocketLoopAsync(CancellationToken ct)
    {
        var socketPath = Path.Combine(Path.GetTempPath(), $"omega-school-ipc-{Environment.ProcessId}.sock");
        if (File.Exists(socketPath)) File.Delete(socketPath);

        using var listener = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
        listener.Bind(new UnixDomainSocketEndPoint(socketPath));
        listener.Listen(4);
        try { if (!OperatingSystem.IsWindows()) File.SetUnixFileMode(socketPath, UnixFileMode.UserRead | UnixFileMode.UserWrite); } catch { }

        try
        {
            while (!ct.IsCancellationRequested)
            {
                using var client = await listener.AcceptAsync(ct);
                await using var stream = new NetworkStream(client, ownsSocket: false);
                using var reader = new StreamReader(stream, Encoding.UTF8, leaveOpen: true);
                await using var writer = new StreamWriter(stream, Encoding.UTF8, leaveOpen: true) { AutoFlush = true };

                var line = await reader.ReadLineAsync(ct);
                var response = await HandleCommandAsync(line ?? string.Empty, ct);
                await writer.WriteLineAsync(response);
            }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { }
        finally
        {
            try { if (File.Exists(socketPath)) File.Delete(socketPath); } catch { }
        }
    }

    public async Task<string> HandleCommandAsync(string commandJson, CancellationToken ct)
    {
        string cmd = "status";
        try
        {
            using var doc = JsonDocument.Parse(commandJson);
            if (doc.RootElement.TryGetProperty("command", out var c)) cmd = c.GetString() ?? "status";
        }
        catch { /* fallback to status */ }

        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();

        bool dbOk;
        try { dbOk = await db.Database.CanConnectAsync(ct); }
        catch { dbOk = false; }

        var uptime = DateTimeOffset.UtcNow - _startedAtUtc;
        var lastBackup = dbOk
            ? await db.BackupRuns.OrderByDescending(b => b.CompletedAtUtc).Select(b => new { b.Status, b.CompletedAtUtc, b.IsVerified }).FirstOrDefaultAsync(ct)
            : null;

        return cmd.ToLowerInvariant() switch
        {
            "diagnostics-redacted" => JsonSerializer.Serialize(new
            {
                component = "OmegaSchool.Api",
                version = "1.0.0",
                dbConnected = dbOk,
                uptimeSeconds = (long)uptime.TotalSeconds,
                os = Environment.OSVersion.ToString(),
                lastBackupStatus = lastBackup?.Status ?? "None",
                lastBackupVerified = lastBackup?.IsVerified ?? false,
                redacted = true
            }),
            _ => JsonSerializer.Serialize(new
            {
                state = dbOk ? (lastBackup?.IsVerified == true ? "Normal" : "Degraded") : "Failed",
                dbConnected = dbOk,
                uptimeSeconds = (long)uptime.TotalSeconds,
                lastBackupAtUtc = lastBackup?.CompletedAtUtc,
                lastBackupVerified = lastBackup?.IsVerified ?? false
            })
        };
    }
}
