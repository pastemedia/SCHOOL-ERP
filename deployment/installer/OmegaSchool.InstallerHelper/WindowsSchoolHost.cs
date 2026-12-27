using System.Diagnostics;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.ServiceProcess;
using System.Text;
using Microsoft.Win32;
using Npgsql;

namespace OmegaSchool.InstallerHelper;

[SupportedOSPlatform("windows")]
internal static class WindowsSchoolHost
{
    private const string Database = "OmegaSchoolDB";
    private const string Api = "OmegaSchoolAPI";

    private static void Run(string executable, params string[] args)
    {
        var info = new ProcessStartInfo(executable) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true };
        foreach (var argument in args) info.ArgumentList.Add(argument);
        using var process = Process.Start(info) ?? throw new IOException($"Cannot start {executable}");
        var output = process.StandardOutput.ReadToEndAsync();
        var errors = process.StandardError.ReadToEndAsync();
        if (!process.WaitForExit(120000))
        {
            process.Kill(entireProcessTree: true);
            throw new System.TimeoutException(Path.GetFileName(executable));
        }
        Console.WriteLine(output.GetAwaiter().GetResult());
        Console.Error.WriteLine(errors.GetAwaiter().GetResult());
        if (process.ExitCode != 0) throw new IOException($"{Path.GetFileName(executable)} failed ({process.ExitCode}).");
    }

    private static string Tool(string name) => Path.Combine(Environment.SystemDirectory, name + ".exe");
    private static string Protect(string value) => "dpapi:" + Convert.ToBase64String(
        ProtectedData.Protect(Encoding.UTF8.GetBytes(value), null, DataProtectionScope.LocalMachine));

    private static string ReadSecret(string path)
    {
        var data = File.ReadAllText(path).Trim();
        if (!data.StartsWith("dpapi:", StringComparison.Ordinal)) throw new InvalidDataException("Expected a protected value.");
        return Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(data[6..]), null, DataProtectionScope.LocalMachine));
    }

    private static string? Image(string name) =>
        Registry.GetValue($@"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\{name}", "ImagePath", null) as string;

    private static void Start(string name)
    {
        using var service = new ServiceController(name);
        if (service.Status == ServiceControllerStatus.Stopped) service.Start();
        service.WaitForStatus(ServiceControllerStatus.Running, TimeSpan.FromSeconds(90));
    }

    public static void Configure(string root, string data, string command)
    {
        var config = Path.Combine(data, "config");
        var token = Path.Combine(config, "bootstrap.token");
        var bin = Path.Combine(root, "pgsql", "bin");
        var db = Path.Combine(data, "db");
        var ctl = Path.Combine(bin, "pg_ctl.exe");
        var api = Path.Combine(root, "api", "OmegaSchool.Api.exe");
        var connection = Path.Combine(config, "database.dpapi");
        var services = new[] { (Api, api), (Database, ctl) };
        foreach (var (service, executable) in services)
        {
            if (Image(service) is not { } image) continue;
            if (!image.StartsWith($"\"{executable}\"", StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException($"Another installation owns {service}.");
        }

        if (command is "stop-host" or "remove-host")
        {
            foreach (var (name, _) in services)
            {
                if (Image(name) is null) continue;
                using var service = new ServiceController(name);
                if (service.Status != ServiceControllerStatus.Stopped)
                {
                    service.Stop();
                    service.WaitForStatus(ServiceControllerStatus.Stopped, TimeSpan.FromSeconds(90));
                }
                if (command == "remove-host") Run(Tool("sc"), "delete", name);
            }
            return;
        }

        if (command == "show-token")
        {
            Console.WriteLine("Local school setup token (do not share):");
            Console.WriteLine(ReadSecret(token));
            Console.WriteLine("Press Enter to close.");
            Console.ReadLine();
            return;
        }

        var versionFile = Path.Combine(db, "PG_VERSION");
        var existing = File.Exists(versionFile);
        if (existing && (File.ReadAllText(versionFile).Trim() != "16" || !File.Exists(connection)))
            throw new InvalidOperationException("Existing data needs manual migration or recovery. No database was initialized.");

        // Keep database files, configuration and the installer journal private.
        Directory.CreateDirectory(data);
        Run(Tool("icacls"), data, "/inheritance:r", "/grant:r", "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-544:(OI)(CI)F");
        foreach (var path in new[] { db, config, Path.Combine(data, "staging") }) Directory.CreateDirectory(path);
        if (Program.Main(["preflight", "--data-root", data, "--install-root", root]) != 0)
            throw new IOException("Insufficient free disk space.");
        if (PortAllocator.FindAvailablePort(54800,54800) != 54800 || PortAllocator.FindAvailablePort(54832,54832) != 54832)
            throw new IOException("The local school server ports are busy.");

        var adminFile = Path.Combine(data, "staging", "provision.dpapi");
        if (!existing)
        {
            var admin = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
            File.WriteAllText(adminFile, Protect(admin));
            // initdb drops the Administrators group from its token. Grant only
            // the invoking identity temporary access to the empty cluster.
            using var identity = System.Security.Principal.WindowsIdentity.GetCurrent();
            var installer = "*" + identity.User!.Value;
            Run(Tool("icacls"), db, "/grant", installer + ":(OI)(CI)M");
            var passwordFile = Path.Combine(data, "staging", Path.GetRandomFileName());
            try
            {
                File.WriteAllText(passwordFile, admin);
                Run(Tool("icacls"), passwordFile, "/grant", installer + ":R");
                Run(Path.Combine(bin, "initdb.exe"), "-D", db, "-U", "postgres", "--encoding=UTF8",
                    "--locale=C", "--auth=scram-sha-256", "--pwfile=" + passwordFile);
            }
            finally
            {
                File.Delete(passwordFile);
                if (Directory.Exists(db)) Run(Tool("icacls"), db, "/remove:g", installer);
            }
            File.WriteAllText(Path.Combine(db, "postgresql.conf"), DedicatedPostgresConfigBuilder.BuildPostgresqlConf(54832));
            File.WriteAllText(Path.Combine(db, "pg_hba.conf"), DedicatedPostgresConfigBuilder.BuildPgHbaConf());
            var appPassword = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
            File.WriteAllText(connection, Protect($"Host=127.0.0.1;Port=54832;Database=omega_school;Username=omega_app;Password={appPassword}"));
        }

        if (Image(Database) is null)
            Run(Tool("sc"), "create", Database, "binPath=", $"\"{ctl}\" runservice -N {Database} -D \"{db}\" -w",
                "start=", "auto", "obj=", @"NT SERVICE\OmegaSchoolDB");
        if (Image(Api) is null)
            Run(Tool("sc"), "create", Api, "binPath=", $"\"{api}\"", "start=", "auto",
                "depend=", Database, "obj=", @"NT SERVICE\OmegaSchoolAPI");
        foreach (var (name, _) in services)
            Run(Tool("icacls"), data, "/grant", $@"NT SERVICE\{name}:(RX)");
        Run(Tool("icacls"), db, "/grant:r", @"NT SERVICE\OmegaSchoolDB:(OI)(CI)M");
        foreach (var directory in new[] { "config", "files", "logs", "backups", Path.Combine("staging", "exports") })
        {
            var path = Directory.CreateDirectory(Path.Combine(data, directory)).FullName;
            Run(Tool("icacls"), path, "/grant:r", @"NT SERVICE\OmegaSchoolAPI:(OI)(CI)M");
        }
        Start(Database);
        if (File.Exists(adminFile))
        {
            var app = new NpgsqlConnectionStringBuilder(ReadSecret(connection));
            var admin = new NpgsqlConnectionStringBuilder
            {
                Host = "127.0.0.1", Port = 54832, Username = "postgres", Database = "postgres",
                Password = ReadSecret(adminFile), Pooling = false
            };
            using var sql = new NpgsqlConnection(admin.ConnectionString);
            sql.Open();
            bool Exists(string query) => new NpgsqlCommand(query, sql).ExecuteScalar() is true;
            if (!Exists("SELECT EXISTS(SELECT FROM pg_roles WHERE rolname='omega_app')"))
            {
                if (app.Password is not { Length: 64 } key || !key.All(Uri.IsHexDigit)) throw new InvalidDataException();
                using var role = new NpgsqlCommand($"CREATE ROLE omega_app LOGIN PASSWORD '{key}'", sql);
                role.ExecuteNonQuery();
            }
            if (!Exists("SELECT EXISTS(SELECT FROM pg_database WHERE datname='omega_school')"))
            {
                using var create = new NpgsqlCommand("CREATE DATABASE omega_school OWNER omega_app", sql);
                create.ExecuteNonQuery();
            }
            File.Move(adminFile, Path.Combine(data, "staging", "recovery.dpapi"), false);
        }
        if (!File.Exists(token)) Program.Main(["generate-bootstrap", "--data-root", data, "--install-root", root]);
        Registry.SetValue($@"HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\{Api}", "Environment",
            new[] { "OMEGA_INSTALLED_SERVICE=1", "OMEGA_DATA_DIR=" + data }, RegistryValueKind.MultiString);
        Start(Api);
        var pinPath = Path.Combine(config, "tls.pin");
        using var handler = new HttpClientHandler { UseProxy = false, AllowAutoRedirect = false };
        handler.ServerCertificateCustomValidationCallback = (_, cert, _, _) => cert != null &&
            cert.GetCertHashString(HashAlgorithmName.SHA256).Equals(File.ReadAllText(pinPath).Trim(), StringComparison.OrdinalIgnoreCase);
        using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(4) };
        using var apiService = new ServiceController(Api);
        for (var i = 0; i < 60; i++)
        {
            apiService.Refresh();
            if (apiService.Status == ServiceControllerStatus.Stopped) throw new IOException("School API stopped during startup. Check the Windows Application event log.");
            try
            {
                using var result = client.GetAsync("https://127.0.0.1:54800/api/v1/health/ready").GetAwaiter().GetResult();
                if (result.IsSuccessStatusCode)
                {
                    File.Copy(pinPath, Path.Combine(root, "client", "school-server.pin"), true);
                    return;
                }
            }
            catch (Exception e) when (e is HttpRequestException or TaskCanceledException) { }
            Thread.Sleep(1000);
        }
        throw new System.TimeoutException("School API readiness check failed.");
    }
}
