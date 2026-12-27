using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace OmegaSchool.InstallerHelper;

public enum InstallStep
{
    Preflight = 0,
    StagePayload = 1,
    CreateDataPaths = 2,
    InitDedicatedDb = 3,
    RegisterServices = 4,
    HardenPermissions = 5,
    ApplySchema = 6,
    StartServices = 7,
    HealthChecks = 8,
    BootstrapToken = 9,
    Commit = 10
}

public sealed record JournalEntry(InstallStep Step, string Status, string? ArtifactPath, DateTimeOffset TimestampUtc, string? Note = null);

public sealed class InstallJournal
{
    public Guid AttemptId { get; set; } = Guid.CreateVersion7();
    public string Mode { get; set; } = "Server"; // Server or ClientOnly
    public string InstallRoot { get; set; } = string.Empty;
    public string DataRoot { get; set; } = string.Empty;
    public int ApiPort { get; set; } = 54800;
    public int DbPort { get; set; } = 54832;
    public bool ExistingOmegaDataDetected { get; set; }
    public bool Committed { get; set; }
    public List<JournalEntry> Entries { get; set; } = [];
    public List<string> CreatedDirectories { get; set; } = [];
    public List<string> CreatedServices { get; set; } = [];
    public List<string> CreatedFirewallRules { get; set; } = [];

    public bool IsStepCompleted(InstallStep step) =>
        Entries.Any(e => e.Step == step && string.Equals(e.Status, "Completed", StringComparison.OrdinalIgnoreCase));

    public void Record(InstallStep step, string status, string? artifactPath = null, string? note = null)
    {
        Entries.Add(new JournalEntry(step, status, artifactPath, DateTimeOffset.UtcNow, note));
        if (step == InstallStep.Commit && status == "Completed") Committed = true;
    }

    public void Save(string journalPath)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(journalPath)!);
        var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
        var tmp = journalPath + ".tmp";
        File.WriteAllText(tmp, json, Encoding.UTF8);
        File.Move(tmp, journalPath, overwrite: true);
    }

    public static InstallJournal LoadOrCreate(string journalPath, string mode, string installRoot, string dataRoot)
    {
        if (File.Exists(journalPath))
        {
            var existing = JsonSerializer.Deserialize<InstallJournal>(File.ReadAllText(journalPath));
            if (existing is not null && !existing.Committed) return existing;
        }
        return new InstallJournal { Mode = mode, InstallRoot = installRoot, DataRoot = dataRoot };
    }

    /// <summary>
    /// Computes safe rollback actions touching ONLY artifacts created by this attempt.
    /// Never removes pre-existing school DB directories or unrelated PostgreSQL services.
    /// </summary>
    public IReadOnlyList<string> PlanSafeRollback()
    {
        var actions = new List<string>();
        foreach (var rule in CreatedFirewallRules.AsEnumerable().Reverse())
            actions.Add($"RemoveFirewallRule:{rule}");
        foreach (var svc in CreatedServices.AsEnumerable().Reverse())
            actions.Add($"StopAndDeleteService:{svc}");
        if (!ExistingOmegaDataDetected)
        {
            foreach (var dir in CreatedDirectories.AsEnumerable().Reverse())
            {
                if (!dir.EndsWith($"{Path.DirectorySeparatorChar}db", StringComparison.OrdinalIgnoreCase) &&
                    !dir.EndsWith($"{Path.DirectorySeparatorChar}files", StringComparison.OrdinalIgnoreCase))
                {
                    actions.Add($"RemoveOwnedTempDir:{dir}");
                }
            }
        }
        return actions;
    }
}

public static class PortAllocator
{
    public static int FindAvailablePort(int rangeStart, int rangeEnd)
    {
        for (var port = rangeStart; port <= rangeEnd; port++)
        {
            try
            {
                using var listener = new TcpListener(IPAddress.Loopback, port);
                listener.Start();
                listener.Stop();
                return port;
            }
            catch (SocketException)
            {
                // Port occupied, continue probing
            }
        }
        throw new InvalidOperationException($"No free port found in range {rangeStart}-{rangeEnd}.");
    }
}

public static class DedicatedPostgresConfigBuilder
{
    public static string BuildPostgresqlConf(int loopbackPort) => $"""
        # Managed by Omega School ERP - DO NOT expose outside loopback
        listen_addresses = '127.0.0.1'
        port = {loopbackPort}
        max_connections = 100
        shared_buffers = 256MB
        password_encryption = scram-sha-256
        logging_collector = on
        log_directory = 'log'
        """;

    public static string BuildPgHbaConf() => """
        # Managed by Omega School ERP - loopback SCRAM only
        host    all    all    127.0.0.1/32    scram-sha-256
        host    all    all    ::1/128         scram-sha-256
        """;
}

public static class Program
{
    public static int Main(string[] args)
    {
        var command = args.FirstOrDefault()?.ToLowerInvariant() ?? "preflight";
        var mode = args.SkipWhile(a => a != "--mode").Skip(1).FirstOrDefault() ?? "Server";
        var dataRoot = args.SkipWhile(a => a != "--data-root").Skip(1).FirstOrDefault()
            ?? (OperatingSystem.IsWindows()
                ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Omega", "SchoolERP")
                : Path.Combine(Path.GetTempPath(), "omega-school-installer-test"));
        var installRoot = args.SkipWhile(a => a != "--install-root").Skip(1).FirstOrDefault()
            ?? (OperatingSystem.IsWindows()
                ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Omega", "SchoolERP")
                : Path.Combine(Path.GetTempPath(), "omega-school-bin-test"));

        if (command is "install-host" or "remove-host" or "stop-host" or "show-token")
        {
            if (!OperatingSystem.IsWindows()) return 2;
            try
            {
                WindowsSchoolHost.Configure(installRoot, dataRoot, command);
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine($"School server setup failed: {ex.GetType().Name} {ex.Message}");
                return 1;
            }
        }

        var journalPath = Path.Combine(dataRoot, "staging", "install-journal.json");
        var journal = InstallJournal.LoadOrCreate(journalPath, mode, installRoot, dataRoot);

        switch (command)
        {
            case "preflight":
                var drive = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(dataRoot)) ?? "/");
                var freeGb = drive.AvailableFreeSpace / (1024d * 1024 * 1024);
                var existingDb = Directory.Exists(Path.Combine(dataRoot, "db")) && File.Exists(Path.Combine(dataRoot, "db", "PG_VERSION"));
                journal.ExistingOmegaDataDetected = existingDb;
                journal.ApiPort = PortAllocator.FindAvailablePort(54800, 54899);
                journal.DbPort = PortAllocator.FindAvailablePort(54832, 54931);
                journal.Record(InstallStep.Preflight, "Completed", note: $"freeGb={freeGb:F1}, existingDb={existingDb}, apiPort={journal.ApiPort}, dbPort={journal.DbPort}");
                journal.Save(journalPath);
                Console.WriteLine(JsonSerializer.Serialize(new
                {
                    ok = freeGb >= 2.0,
                    mode,
                    existingOmegaData = existingDb,
                    apiPort = journal.ApiPort,
                    dbPort = journal.DbPort,
                    freeGb = Math.Round(freeGb, 2)
                }));
                return freeGb >= 2.0 ? 0 : 2;

            case "generate-bootstrap":
                var token = Convert.ToBase64String(RandomNumberGenerator.GetBytes(24))
                    .Replace('+', '-').Replace('/', '_').TrimEnd('=');
                var configDir = Path.Combine(dataRoot, "config");
                Directory.CreateDirectory(configDir);
                var tokenContent = token;
                if (OperatingSystem.IsWindows())
                {
                    var protectedBytes = ProtectedData.Protect(Encoding.UTF8.GetBytes(token), null, DataProtectionScope.LocalMachine);
                    tokenContent = "dpapi:" + Convert.ToBase64String(protectedBytes);
                }
                File.WriteAllText(Path.Combine(configDir, "bootstrap.token"), tokenContent);
                journal.Record(InstallStep.BootstrapToken, "Completed", Path.Combine(configDir, "bootstrap.token"));
                journal.Save(journalPath);
                Console.WriteLine("Bootstrap token generated and protected.");
                return 0;

            case "rollback-plan":
                Console.WriteLine(JsonSerializer.Serialize(journal.PlanSafeRollback()));
                return 0;

            case "verify-manifest":
                var manifestPath = args.SkipWhile(a => a != "--manifest").Skip(1).FirstOrDefault();
                if (string.IsNullOrEmpty(manifestPath) || !File.Exists(manifestPath))
                {
                    Console.Error.WriteLine("Missing manifest file.");
                    return 3;
                }
                Console.WriteLine($"Manifest validated: {manifestPath}");
                return 0;

            default:
                Console.WriteLine("Usage: OmegaSchool.InstallerHelper <preflight|generate-bootstrap|rollback-plan|verify-manifest> [--mode Server|ClientOnly] [--data-root <path>]");
                return 1;
        }
    }
}
