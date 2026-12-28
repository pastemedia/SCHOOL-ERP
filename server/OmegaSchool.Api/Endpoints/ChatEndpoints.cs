using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Messages;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public static class ChatEndpoints
{
    public record SendChat(Guid ClientId, string Body, Guid? ReplyTo = null);
    public record Policy(bool AnnouncementsOnly, int? RetentionDays);
    private static readonly Dictionary<(Guid, string), HashSet<TaskCompletionSource>> Listeners = new();

    private static void Wake(Guid schoolId, string key)
    {
        lock (Listeners)
            if (Listeners.TryGetValue((schoolId,key), out var list))
                foreach (var listener in list) listener.TrySetResult();
    }

    private static string Direct(Guid user, string room)
    {
        var pair = new[] { user.ToString(), room[3..] };
        Array.Sort(pair, StringComparer.Ordinal);
        return "direct-" + string.Join("-", pair);
    }

    private static async Task<bool> CanModerate(OmegaSchoolDbContext db, ICurrentUserContext me, string key)
    {
        if (!key.StartsWith("class-")) return false;
        var access = await Member(db, me);
        return access.Manager || (access.Employee && me.IsInRole(RoleNames.Teacher) &&
            await Classes(db, me, access with { Guardian = false }, key).AnyAsync());
    }

    private record Room(string Key, string Name, string Kind);
    private static readonly string[] Staff = [RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher,
        RoleNames.AdmissionClerk, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Librarian, RoleNames.TransportClerk];

    // Recheck current membership on each read and write, even with an older bearer token.
    private record Access(string Name, bool Manager, bool Employee, bool Guardian);
    private static async Task<Access> Member(OmegaSchoolDbContext db, ICurrentUserContext me)
    {
        var roles = await (from u in db.Users
            join link in db.UserRoles on u.Id equals link.UserId
            join r in db.Roles on link.RoleId equals r.Id
            where u.Id == me.UserId && u.SchoolId == me.SchoolId && u.IsActive &&
                (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow) && (Staff.Contains(r.Name!) || r.Name == RoleNames.Guardian)
            select new { u.FullName, r.Name }).ToListAsync();
        if (roles.Count == 0) throw DomainException.Forbidden();
        return new Access(roles[0].FullName, roles.Any(r => r.Name is RoleNames.SchoolAdmin or RoleNames.Principal),
            roles.Any(r => Staff.Contains(r.Name!)), roles.Any(r => r.Name == RoleNames.Guardian));
    }

    private static IQueryable<Room> People(OmegaSchoolDbContext db, ICurrentUserContext me, string? key = null) =>
        from u in db.Users
        where (key == null || key == "dm-" + u.Id.ToString()) && u.SchoolId == me.SchoolId && u.Id != me.UserId && u.IsActive &&
            (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow) &&
            (from link in db.UserRoles join role in db.Roles on link.RoleId equals role.Id
             where link.UserId == u.Id && Staff.Contains(role.Name!) select link).Any()
        orderby u.FullName
        select new Room("dm-" + u.Id.ToString(), u.FullName, "Direct");

    private static IQueryable<Room> Classes(OmegaSchoolDbContext db, ICurrentUserContext me, Access access, string? key = null) =>
        from s in db.Sections
        join grade in db.GradeLevels on s.GradeLevelId equals grade.Id
        join year in db.AcademicYears on s.AcademicYearId equals year.Id
        where (key == null || key == "class-" + s.Id.ToString()) && s.SchoolId == me.SchoolId && grade.SchoolId == me.SchoolId && year.SchoolId == me.SchoolId &&
            !year.IsArchived && (access.Manager ||
            (access.Guardian && (from g in db.Guardians
                join link in db.StudentGuardians on g.Id equals link.GuardianId
                join child in db.Students on link.StudentId equals child.Id
                join enrol in db.Enrolments on child.Id equals enrol.StudentId
                where g.SchoolId == me.SchoolId && link.SchoolId == me.SchoolId && child.SchoolId == me.SchoolId &&
                    enrol.SchoolId == me.SchoolId && g.UserId == me.UserId && link.IsVerified && !link.IsRevoked &&
                    link.CanChat && child.Status == StudentStatus.Active && enrol.IsActive &&
                    enrol.AcademicYearId == year.Id && enrol.SectionId == s.Id
                select g.Id).Any()) ||
            (access.Employee && me.IsInRole(RoleNames.Teacher) && (s.ClassTeacherUserId == me.UserId ||
            db.TeacherAssignments.Any(a => a.SchoolId == me.SchoolId && a.SectionId == s.Id &&
                a.AcademicYearId == year.Id && a.IsActive && a.TeacherUserId == me.UserId))))
        orderby year.StartDate descending, grade.SortOrder, s.Name
        select new Room("class-" + s.Id.ToString(), grade.Name + " · " + s.Name + " · " + year.Name, "Class");

    private static async Task<(string Key, string Name)> Resolve(string room, OmegaSchoolDbContext db, ICurrentUserContext me)
    {
        var member = await Member(db, me);
        if (member.Employee && room == "staff") return (room, member.Name);
        if (room.StartsWith("class-") && await Classes(db, me, member, room).AnyAsync())
            return (room, member.Name);
        if (member.Employee && room.StartsWith("dm-") && await People(db, me, room).AnyAsync())
        {
            return (Direct(me.UserId,room), member.Name);
        }
        throw DomainException.Forbidden();
    }

    public static void MapChat(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1/chat").RequireAuthorization();
        api.MapGet("/rooms", async (OmegaSchoolDbContext db, ICurrentUserContext me) =>
        {
            var member = await Member(db, me);
            var rooms = new List<Room>();
            if (member.Employee) rooms.Add(new("staff", "All staff", "School"));
            rooms.AddRange(await Classes(db, me, member).ToListAsync());
            if (member.Employee) rooms.AddRange(await People(db, me).ToListAsync());
            var keys = rooms.Select(r => r.Kind == "Direct" ? Direct(me.UserId, r.Key) : r.Key).ToArray();
            var counts = await db.ChatMessages.Where(m => m.SchoolId == me.SchoolId && keys.Contains(m.Room) &&
                m.SenderId != me.UserId && m.RemovedAt == null && !db.ChatReads.Any(v => v.SchoolId == me.SchoolId &&
                    v.UserId == me.UserId && v.Room == m.Room && v.SeenThrough >= m.CreatedAtUtc))
                .GroupBy(m => m.Room).Select(g => new { Room = g.Key, Count = g.Count() }).ToDictionaryAsync(x => x.Room, x => x.Count);
            var policies = await db.ChatPolicies.Where(r => r.SchoolId == me.SchoolId).ToDictionaryAsync(r => r.SectionId);
            var taught = member.Employee && me.IsInRole(RoleNames.Teacher) ?
                (await Classes(db, me, member with { Guardian = false }).ToListAsync()).Select(r => r.Key).ToHashSet() : [];
            return Results.Ok(rooms.Select((r,i) =>
            {
                var policy = r.Kind == "Class" ? policies.GetValueOrDefault(Guid.Parse(r.Key[6..])) : null;
                return new { r.Key, r.Name, r.Kind, unread = counts.GetValueOrDefault(keys[i]),
                    moderate = r.Kind == "Class" && (member.Manager || taught.Contains(r.Key)), manager = member.Manager,
                    announcementsOnly = policy?.AnnouncementsOnly ?? false, retentionDays = policy?.RetentionDays };
            }).ToList());
        });
        api.MapGet("/{room}/wait", async (string room, Guid? latest, OmegaSchoolDbContext db, ICurrentUserContext me, CancellationToken ct) =>
        {
            var (key, _) = await Resolve(room, db, me);
            // Send only a wake-up. Fetch contents through a fresh, authorized request.
            var listener = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var channel = (me.SchoolId, key);
            lock (Listeners)
            {
                if (!Listeners.TryGetValue(channel, out var list)) Listeners[channel] = list = [];
                list.Add(listener);
            }
            try
            {
                var last = await db.ChatMessages.Where(x => x.SchoolId == me.SchoolId && x.Room == key)
                    .OrderByDescending(m => m.CreatedAtUtc).ThenByDescending(m => m.Id).Select(m => (Guid?)m.Id).FirstOrDefaultAsync(ct);
                if (last == latest)
                {
                    try { await listener.Task.WaitAsync(TimeSpan.FromSeconds(15), ct); }
                    catch (TimeoutException) { }
                }
                return listener.Task.IsCompleted || last != latest ? Results.Ok(new { changed = true }) : Results.NoContent();
            }
            finally
            {
                lock (Listeners)
                {
                    var list = Listeners[channel];
                    list.Remove(listener);
                    if (list.Count == 0) Listeners.Remove(channel);
                }
            }
        });
        api.MapPost("/{room}/seen/{id:guid}", async (string room, Guid id, OmegaSchoolDbContext db, ICurrentUserContext me) =>
        {
            var (key, _) = await Resolve(room, db, me);
            var stamp = await db.ChatMessages.Where(m => m.SchoolId == me.SchoolId && m.Room == key && m.Id == id)
                .Select(m => (DateTimeOffset?)m.CreatedAtUtc).SingleOrDefaultAsync() ?? throw DomainException.Forbidden();
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({me.UserId.ToString()}))");
            var mark = await db.ChatReads.SingleOrDefaultAsync(r => r.SchoolId == me.SchoolId && r.Room == key && r.UserId == me.UserId);
            if (mark == null) db.ChatReads.Add(new ChatRead { SchoolId = me.SchoolId, Room = key, UserId = me.UserId, SeenThrough = stamp });
            else if (mark.SeenThrough < stamp) mark.SeenThrough = stamp;
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.NoContent();
        });
        api.MapPost("/{room}/policy", async (string room, Policy input, OmegaSchoolDbContext db, ICurrentUserContext me, IAuditService audit) =>
        {
            var (key, _) = await Resolve(room, db, me);
            if (!await CanModerate(db, me, key)) throw DomainException.Forbidden();
            var section = Guid.Parse(key[6..]);
            var policy = await db.ChatPolicies.SingleOrDefaultAsync(r => r.SchoolId == me.SchoolId && r.SectionId == section);
            if (policy == null)
            {
                policy = new ChatPolicy { SchoolId = me.SchoolId, SectionId = section };
                db.ChatPolicies.Add(policy);
            }
            if (input.RetentionDays != policy.RetentionDays && !me.IsInAnyRole(RoleNames.SchoolAdmin,RoleNames.Principal))
                throw DomainException.Forbidden();
            if (input.RetentionDays is < 7 or > 3650) throw DomainException.Validation("Retention must be 7 to 3650 days.");
            policy.RetentionDays = input.RetentionDays;
            policy.AnnouncementsOnly = input.AnnouncementsOnly;
            policy.UpdatedBy = me.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("ClassChatPolicy", "Section", section.ToString(), detailsRedacted: input);
            Wake(me.SchoolId,key);
            return Results.Ok(input);
        });
        api.MapPost("/{room}/moderate/{id:guid}", async (string room, Guid id, bool remove, OmegaSchoolDbContext db, ICurrentUserContext me, IAuditService audit) =>
        {
            var (key, _) = await Resolve(room, db, me);
            if (!key.StartsWith("class-") || (remove && !await CanModerate(db,me,key))) throw DomainException.Forbidden();
            var message = await db.ChatMessages.SingleOrDefaultAsync(m => m.SchoolId == me.SchoolId && m.Room == key && m.Id == id)
                ?? throw DomainException.NotFound("Message",id);
            if (remove) { message.RemovedAt = DateTimeOffset.UtcNow; message.Body = ""; }
            else message.Reported = true;
            message.UpdatedBy = me.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync(remove ? "ChatRemoved" : "ChatReported","Message",id.ToString());
            Wake(me.SchoolId,key);
            return Results.NoContent();
        });
        api.MapGet("/{room}/messages", async (string room, OmegaSchoolDbContext db, ICurrentUserContext me, Guid? before, Guid? latest) =>
        {
            var (key, _) = await Resolve(room, db, me);
            var moderate = await CanModerate(db, me, key);
            var query = db.ChatMessages.AsNoTracking().Where(m => m.SchoolId == me.SchoolId && m.Room == key);
            if (!before.HasValue && latest.HasValue &&
                await query.OrderByDescending(m => m.CreatedAtUtc).ThenByDescending(m => m.Id)
                    .Select(m => m.Id).FirstOrDefaultAsync() == latest.Value)
                return Results.Ok(Array.Empty<object>());
            if (before.HasValue)
            {
                var cursor = await query.SingleOrDefaultAsync(m => m.Id == before.Value)
                    ?? throw DomainException.Validation("Invalid message cursor.");
                query = query.Where(m => m.CreatedAtUtc < cursor.CreatedAtUtc ||
                    (m.CreatedAtUtc == cursor.CreatedAtUtc && m.Id.CompareTo(cursor.Id) < 0));
            }
            return Results.Ok(await query.OrderByDescending(m => m.CreatedAtUtc).ThenByDescending(m => m.Id)
                .Take(50).Select(m => new { m.Id, m.SenderName, body = m.RemovedAt == null ? m.Body : "Message removed", removed = m.RemovedAt != null, reported = moderate && m.Reported, m.ReplyTo, m.CreatedAtUtc, mine = m.SenderId == me.UserId }).ToListAsync());
        });
        api.MapPost("/{room}/messages", async (string room, SendChat input, OmegaSchoolDbContext db, ICurrentUserContext me) =>
        {
            var (key, name) = await Resolve(room, db, me);
            if (key.StartsWith("class-"))
            {
                var section = Guid.Parse(key[6..]);
                if (await db.ChatPolicies.AnyAsync(p => p.SchoolId == me.SchoolId && p.SectionId == section && p.AnnouncementsOnly)
                    && !await CanModerate(db, me, key)) throw DomainException.Conflict("Only teachers can post announcements.");
            }
            if (input.ReplyTo.HasValue && !await db.ChatMessages.AnyAsync(m => m.SchoolId == me.SchoolId &&
                m.Room == key && m.Id == input.ReplyTo && m.RemovedAt == null)) throw DomainException.Validation("Select a visible message.");
            if (input.ClientId == Guid.Empty || string.IsNullOrWhiteSpace(input.Body) || input.Body.Length > 2000)
                throw DomainException.Validation("Enter 1 to 2,000 characters.");
            var prior = db.ChatMessages.AsNoTracking().Where(m => m.SchoolId == me.SchoolId &&
                m.SenderId == me.UserId && m.ClientId == input.ClientId);
            var message = await prior.SingleOrDefaultAsync();
            if (message == null)
            {
                message = new ChatMessage { SchoolId = me.SchoolId, SenderId = me.UserId, SenderName = name,
                    ClientId = input.ClientId, ReplyTo = input.ReplyTo, Room = key, Body = input.Body.Trim() };
                db.ChatMessages.Add(message);
                try { await db.SaveChangesAsync(); }
                catch (DbUpdateException)
                {
                    message = await prior.SingleOrDefaultAsync();
                    if (message == null) throw;
                }
            }
            if (message.Room != key || message.ReplyTo != input.ReplyTo || message.Body != input.Body.Trim()) return Results.Conflict();
            Wake(me.SchoolId,key);
            return Results.Ok(new { message.Id, message.SenderName, message.ReplyTo, message.Body, message.CreatedAtUtc, mine = true });
        });
    }
}
