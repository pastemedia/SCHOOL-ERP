using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Lms;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public record InkLine(uint Color, double[] Points, double Width = 6, string? Text = null);
public record BoardPages(bool Portrait, bool Grid, InkLine[][] Pages, string?[]? Images = null)
{
    public bool Valid() => Pages is { Length: > 0 and <= 100 } &&
        (Images == null || (Images.Length == Pages.Length && Images.Count(x => x != null) <= 4 &&
          Images.Sum(x => x?.Length ?? 0) <= 3000000 && Images.All(IsPageImage))) &&
        Pages.All(page => page is { Length: <= 5000 } && page.All(line =>
        line is { Width: >= 1 and <= 90 } && (line.Text?.Length ?? 0) <= 300 && line.Points is { Length: >= 2 } p && p.Length % 2 == 0 &&
        p.All(v => double.IsFinite(v) && Math.Abs(v) <= 10000))) &&
        Pages.Sum(page => page.Sum(line => line.Points.Length)) <= 300000;
    private static bool IsPageImage(string? value)
    {
        if (value == null) return true;
        if (value.Length > 1500000 || !value.StartsWith("iVBORw0KGgo", StringComparison.Ordinal)) return false;
        var buffer = new byte[value.Length];
        if (!Convert.TryFromBase64String(value, buffer, out var length) || length < 32) return false;
        var width = System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(buffer.AsSpan(16,4));
        var height = System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(buffer.AsSpan(20,4));
        return width is > 0 and <= 1280 && height is > 0 and <= 1280;
    }
}
public record BoardSave(string Title, int Revision, BoardPages Drawing);
public record RegisterDisplay(string Room, string Asset, Guid? SectionId = null, string? Model = null, string? ServiceNotes = null);
public record CastUpdate(Guid Session, BoardPages? Drawing, bool Heartbeat = false);
public record CastFrame(Guid Owner, Guid Session, Guid Stamp, BoardPages Drawing);

public static class SmartboardEndpoints
{
    private static bool Manager(ICurrentUserContext user) =>
        user.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal);
    private static void Check(ICurrentUserContext user, bool admin = false)
    {
        if (!Manager(user) && (admin || !user.IsInRole(RoleNames.Teacher)))
            throw DomainException.Forbidden();
    }
    private static string Hash(string token) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
    private static readonly JsonSerializerOptions Web = new(JsonSerializerDefaults.Web);

    public static void MapSmartboards(this WebApplication app)
    {
        // Live strokes are transient. A restart requires presenters to reconnect.
        var live = new MemoryCache(new MemoryCacheOptions { SizeLimit = 64000000 });
        app.Lifetime.ApplicationStopped.Register(live.Dispose);
        var gate = new object();
        var api = app.MapGroup("/api/v1/smartboards").RequireAuthorization();
        api.MapGet("/files", async (ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            return await db.Set<BoardFile>().Where(x => x.SchoolId == user.SchoolId && x.OwnerId == user.UserId)
                .OrderByDescending(x => x.Updated).Select(x => new { x.Id, x.Title, x.Revision, x.Updated, x.Archived }).ToListAsync();
        });
        api.MapGet("/files/{id:guid}", async (Guid id, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var file = await db.Set<BoardFile>().AsNoTracking().SingleOrDefaultAsync(x =>
                x.Id == id && x.SchoolId == user.SchoolId && x.OwnerId == user.UserId);
            return file == null ? Results.NotFound() : Results.Ok(new { file.Id, file.Title, file.Revision,
                drawing = JsonSerializer.Deserialize<BoardPages>(file.Pages, Web) });
        });
        api.MapPut("/files/{id:guid}", async (Guid id, BoardSave input, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            if (input.Drawing?.Valid() != true || string.IsNullOrWhiteSpace(input.Title) || input.Title.Length > 120)
                return Results.BadRequest();
            var file = await db.Set<BoardFile>().SingleOrDefaultAsync(x =>
                x.Id == id && x.SchoolId == user.SchoolId && x.OwnerId == user.UserId);
            if ((file?.Revision ?? 0) != input.Revision) return Results.Conflict();
            if (file == null)
            {
                file = new BoardFile { Id = id, SchoolId = user.SchoolId, OwnerId = user.UserId };
                db.Add(file);
            }
            else
            {
                if (file.Archived) return Results.Conflict();
                db.Add(new BoardRevision { FileId = id, Revision = file.Revision, Updated = file.Updated,
                    Title = file.Title, Pages = file.Pages });
            }
            file.Title = input.Title.Trim();
            file.Revision++;
            file.Updated = DateTimeOffset.UtcNow;
            file.Pages = JsonSerializer.Serialize(input.Drawing, Web);
            try { await db.SaveChangesAsync(); }
            catch (DbUpdateException ex) when (Conflict(ex)) { return Results.Conflict(); }
            return Results.Ok(new { file.Id, file.Revision });
        });
        api.MapGet("/files/{id:guid}/history", async (Guid id, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var files = db.Set<BoardFile>().Where(x => x.Id == id && x.SchoolId == user.SchoolId && x.OwnerId == user.UserId);
            return await db.Set<BoardRevision>().Where(x => files.Any(f => f.Id == x.FileId))
                .OrderByDescending(x => x.Revision).Select(x => new { x.Title, x.Revision, x.Updated }).ToListAsync();
        });
        api.MapGet("/files/{id:guid}/history/{revision:int}", async (Guid id, int revision, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var item = await db.Set<BoardRevision>().SingleOrDefaultAsync(x => x.FileId == id && x.Revision == revision &&
                db.Set<BoardFile>().Any(f => f.Id == x.FileId && f.SchoolId == user.SchoolId && f.OwnerId == user.UserId));
            return item == null ? Results.NotFound() : Results.Ok(new { item.Title, drawing = JsonSerializer.Deserialize<BoardPages>(item.Pages, Web) });
        });
        api.MapPatch("/files/{id:guid}/{revision:int}/archive", async (Guid id, int revision, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var changed = await db.Set<BoardFile>().Where(x => x.Id == id && x.SchoolId == user.SchoolId &&
                x.OwnerId == user.UserId && x.Revision == revision).ExecuteUpdateAsync(s => s
                .SetProperty(x => x.Archived, x => !x.Archived).SetProperty(x => x.Revision, x => x.Revision + 1));
            return changed == 1 ? Results.Ok(new { done = true }) : Results.Conflict();
        });
        api.MapDelete("/files/{id:guid}/{revision:int}", async (Guid id, int revision, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var count = await db.Set<BoardFile>().Where(x => x.Id == id && x.SchoolId == user.SchoolId &&
                x.OwnerId == user.UserId && x.Archived && x.Revision == revision).ExecuteDeleteAsync();
            return count == 1 ? Results.Ok(new { deleted = true }) : Results.Conflict();
        });

        api.MapGet("/displays", async (IResourceAuthorizationService auth, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var query = db.Set<ClassroomDisplay>().AsNoTracking().Where(d => d.SchoolId == user.SchoolId);
            if (!Manager(user))
            {
                var ids = (await auth.GetAssignedSectionIdsAsync()).ToArray();
                query = query.Where(d => d.SectionId != null && ids.Contains(d.SectionId.Value) && d.Expires > DateTimeOffset.UtcNow);
            }
            var admin = Manager(user);
            var displays = await query
                .OrderBy(d => d.Room).ToListAsync();
            return displays.Select(d => new { d.Id, d.Room, d.Asset, d.Model, d.SectionId, d.Expires, serviceNotes = admin ? d.ServiceNotes : null, d.Blanked, d.Maintenance,
                hardware = admin ? PanelControl.Available(app.Configuration, d) : Array.Empty<string>(),
                online = live.TryGetValue(d.Id, out _), presenting = live.TryGetValue(d.Version, out _) });
        });
        api.MapPatch("/displays", async (RegisterDisplay input, ICurrentUserContext user, OmegaSchoolDbContext db, HttpResponse response) =>
        {
            Check(user, true);
            if (string.IsNullOrWhiteSpace(input.Room) || string.IsNullOrWhiteSpace(input.Asset) ||
                input.Room.Length > 80 || input.Asset.Length > 80) return Results.BadRequest();
            if ((input.Model?.Length ?? 0) > 100 || (input.ServiceNotes?.Length ?? 0) > 500 ||
                input.SectionId != null && !await db.Sections.AnyAsync(x => x.SchoolId == user.SchoolId && x.Id == input.SectionId))
                return Results.BadRequest();
            var token = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
            var display = new ClassroomDisplay { Id = Guid.NewGuid(), SchoolId = user.SchoolId,
                SectionId = input.SectionId, Model = input.Model ?? "", ServiceNotes = input.ServiceNotes ?? "",
                Expires = DateTimeOffset.UtcNow.AddHours(8), Room = input.Room.Trim(), Asset = input.Asset.Trim().ToUpperInvariant(), Version = Guid.NewGuid(), TokenHash = Hash(token) };
            db.Add(display);
            try { await db.SaveChangesAsync(); }
            catch (DbUpdateException ex) when (Conflict(ex)) { return Results.Conflict(); }
            response.Headers.CacheControl = "no-store";
            return Results.Ok(new { display.Id, token });
        });
        api.MapPatch("/displays/{id:guid}/{command}", async (Guid id, string command, ICurrentUserContext user, OmegaSchoolDbContext db, HttpResponse response, IAuditService audit) =>
        {
            Check(user, true);
            var d = await db.Set<ClassroomDisplay>().SingleOrDefaultAsync(x => x.Id == id && x.SchoolId == user.SchoolId);
            if (d == null) return Results.NotFound();
            if (command.StartsWith("panel-", StringComparison.Ordinal))
                return await PanelControl.Send(app.Configuration, d, command[6..], audit);
            var old = d.Version;
            response.Headers.CacheControl = "no-store";
            string? renewed = null;
            switch (command)
            {
                case "renew":
                    renewed = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
                    d.TokenHash = Hash(renewed);
                    d.Expires = DateTimeOffset.UtcNow.AddHours(8);
                    d.Version = Guid.NewGuid();
                    break;
                case "blank": d.Blanked = true; break;
                case "resume": d.Blanked = d.Maintenance = false; break;
                case "maintenance": d.Maintenance = true; d.Version = Guid.NewGuid(); break;
                case "revoke": db.Remove(d); break;
                default: return Results.BadRequest();
            }
            try { await db.SaveChangesAsync(); }
            catch (DbUpdateConcurrencyException) { return Results.Conflict(); }
            if (command is "maintenance" or "revoke" or "renew") live.Remove(old);
            if (command == "renew") live.Remove(id);
            return Results.Ok(new { done = true, token = renewed });
        });
        api.MapPatch("/cast/{id:guid}", async (Guid id, CastUpdate input, IResourceAuthorizationService auth, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            Check(user);
            var d = await db.Set<ClassroomDisplay>().AsNoTracking().SingleOrDefaultAsync(x => x.Id == id && x.SchoolId == user.SchoolId);
            if (d == null || d.Maintenance || !(d.Expires > DateTimeOffset.UtcNow)) return Results.NotFound();
            if (!Manager(user) && (d.SectionId == null || !(await auth.GetAssignedSectionIdsAsync()).Contains(d.SectionId.Value)))
                throw DomainException.Forbidden();
            if (input.Session == Guid.Empty || input.Drawing != null &&
                (input.Drawing.Pages?.Length != 1 || !input.Drawing.Valid())) return Results.BadRequest();
            lock (gate)
            {
                var previous = live.Get<CastFrame>(d.Version);
                if (previous != null && (previous.Owner != user.UserId || previous.Session != input.Session))
                    return Results.Conflict();
                if (input.Drawing == null && !input.Heartbeat) live.Remove(d.Version);
                else
                {
                    if (!live.TryGetValue(id, out _)) return Results.Conflict();
                    var frame = input.Drawing == null ? previous :
                        new CastFrame(user.UserId, input.Session, Guid.NewGuid(), input.Drawing);
                    if (frame == null) return Results.Conflict();
                    var size = 1024 + 2 * (frame.Drawing.Images?[0]?.Length ?? 0) + frame.Drawing.Pages[0].Sum(line => 128 + 8 * line.Points.Length + 2 * (line.Text?.Length ?? 0));
                    live.Set(d.Version, frame, new MemoryCacheEntryOptions().SetSize(size).SetAbsoluteExpiration(TimeSpan.FromSeconds(10)));
                    if (!ReferenceEquals(live.Get<CastFrame>(d.Version), frame)) return Results.StatusCode(503);
                }
                return Results.Ok(new { d.Blanked });
            }
        });

        app.MapGet("/board", (HttpResponse response) =>
        {
            response.Headers["Content-Security-Policy"] = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; media-src blob:; frame-ancestors 'none'";
            return Results.Content(Receiver.Html, "text/html; charset=utf-8");
        }).AllowAnonymous();
        app.MapGet("/board/frame", async (HttpContext http, OmegaSchoolDbContext db) =>
        {
            http.Response.Headers.CacheControl = "no-store";
            var token = http.Request.Headers["X-Board-Key"].ToString();
            if (token.Length != 64) return Results.Unauthorized();
            var hash = Hash(token);
            var d = await db.Set<ClassroomDisplay>().AsNoTracking().SingleOrDefaultAsync(x => x.TokenHash == hash && x.Expires > DateTimeOffset.UtcNow);
            if (d == null) return Results.Unauthorized();
            live.Set(d.Id, true, new MemoryCacheEntryOptions().SetSize(128).SetAbsoluteExpiration(TimeSpan.FromSeconds(8)));
            if (d.Blanked || d.Maintenance) return Results.Ok(new { state = "blank" });
            var frame = live.Get<CastFrame>(d.Version);
            if (frame == null) return Results.Ok(new { state = "ready", d.Room });
            if (http.Request.Headers.IfNoneMatch == $"\"{frame.Stamp}\"") return Results.StatusCode(304);
            http.Response.Headers.ETag = $"\"{frame.Stamp}\"";
            return Results.Ok(new { state = "live", frame.Drawing });
        }).AllowAnonymous();
    }
    private static bool Conflict(DbUpdateException ex) => ex is DbUpdateConcurrencyException ||
        ex.InnerException is Npgsql.PostgresException { SqlState: "23505" };
}
