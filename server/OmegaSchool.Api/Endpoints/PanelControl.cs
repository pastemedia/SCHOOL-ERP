using System.Net.Http.Headers;
using System.Text.RegularExpressions;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Lms;

namespace OmegaSchool.Api.Endpoints;

internal static class PanelControl
{
    private static readonly HttpClient Client = new(new SocketsHttpHandler
    {
        AllowAutoRedirect = false, UseCookies = false, PooledConnectionLifetime = TimeSpan.FromMinutes(5)
    }) { Timeout = TimeSpan.FromSeconds(12) };

    private static readonly string[] Commands = ["power-on", "power-off", "hdmi-1", "hdmi-2", "firmware"];

    private static IConfigurationSection Panel(IConfiguration config, ClassroomDisplay display) =>
        config.GetSection($"ClassroomHardware:{display.SchoolId}:Panels:{display.Id}");

    internal static string[] Available(IConfiguration config, ClassroomDisplay display)
    {
        var panel = Panel(config, display);
        return Commands.Where(c => Regex.IsMatch(panel[c] ?? "", @"\Ascript\.[a-z0-9_]{1,100}\z")).ToArray();
    }

    internal static async Task<IResult> Send(IConfiguration config, ClassroomDisplay display, string command, IAuditService audit)
    {
        if (!Available(config, display).Contains(command)) return Results.NotFound();
        if (command == "firmware" && !display.Maintenance) return Results.Conflict();
        var school = config.GetSection($"ClassroomHardware:{display.SchoolId}");
        if (!Uri.TryCreate(school["Origin"], UriKind.Absolute, out var origin) ||
            origin.Scheme != "https" || !string.IsNullOrEmpty(origin.UserInfo) ||
            string.IsNullOrWhiteSpace(school["Token"])) return Results.StatusCode(503);
        var script = Panel(config, display)[command];
        using var request = new HttpRequestMessage(HttpMethod.Post, new Uri(origin, "/api/services/script/turn_on"));
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", school["Token"]);
        request.Content = JsonContent.Create(new { entity_id = script });
        await audit.RecordAsync("Display.Requested", "ClassroomDisplay", display.Id.ToString(), detailsRedacted: new { command });
        try
        {
            using var response = await Client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead);
            if (response.IsSuccessStatusCode)
                return Results.Ok(new { accepted = true });
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException) { }
        return Results.StatusCode(502);
    }
}
