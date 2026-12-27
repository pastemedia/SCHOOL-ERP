using System.IO.Pipes;
using System.Text;
using System.Text.Json;

namespace OmegaSchool.ServerManager;

public static class Program
{
    public const string PipeName = "OmegaSchool_Control_v1";

    public static async Task<int> Main(string[] args)
    {
        var command = args.FirstOrDefault()?.ToLowerInvariant() ?? "status";
        if (command is "help" or "--help" or "-h")
        {
            Console.WriteLine("Omega School ERP Server Manager");
            Console.WriteLine("Commands: status | diagnostics-redacted | service-info");
            return 0;
        }

        if (command == "service-info")
        {
            Console.WriteLine(JsonSerializer.Serialize(new
            {
                dbService = "OmegaSchoolDB",
                apiService = "OmegaSchoolAPI",
                optionalConnectorService = "OmegaSchoolConnector",
                ipcPipe = PipeName,
                platform = Environment.OSVersion.ToString()
            }, new JsonSerializerOptions { WriteIndented = true }));
            return 0;
        }

        if (!OperatingSystem.IsWindows())
        {
            Console.WriteLine(JsonSerializer.Serialize(new
            {
                state = "Unavailable",
                message = "Named Pipe Server Manager IPC is available on Windows host installations."
            }));
            return 0;
        }

        try
        {
            await using var client = new NamedPipeClientStream(".", PipeName, PipeDirection.InOut, PipeOptions.Asynchronous);
            await client.ConnectAsync(3000);
            await using var writer = new StreamWriter(client, Encoding.UTF8, leaveOpen: true) { AutoFlush = true };
            using var reader = new StreamReader(client, Encoding.UTF8, leaveOpen: true);
            await writer.WriteLineAsync(JsonSerializer.Serialize(new { command }));
            var reply = await reader.ReadLineAsync();
            Console.WriteLine(reply ?? "{}");
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(JsonSerializer.Serialize(new { state = "Failed", error = ex.Message }));
            return 1;
        }
    }
}
